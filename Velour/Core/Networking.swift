import Foundation
import Darwin

// MARK: - Trust for TVs on the local network

/// Samsung (port 8002), LG (port 3001) and Vizio use self-signed certificates.
/// We accept them **only** for private (LAN) addresses.
final class LocalNetworkTrust: NSObject, URLSessionDelegate, URLSessionWebSocketDelegate, @unchecked Sendable {
    static let shared = LocalNetworkTrust()

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        handle(challenge, completionHandler)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        handle(challenge, completionHandler)
    }

    private func handle(_ challenge: URLAuthenticationChallenge,
                        _ completion: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        if space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           NetworkInfo.isPrivateIPv4(space.host),
           let trust = space.serverTrust {
            completion(.useCredential, URLCredential(trust: trust))
        } else {
            completion(.performDefaultHandling, nil)
        }
    }
}

enum LocalHTTP {
    static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4
        cfg.timeoutIntervalForResource = 8
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg, delegate: LocalNetworkTrust.shared, delegateQueue: nil)
    }()

    @discardableResult
    static func request(_ url: URL, method: String = "GET", body: Data? = nil,
                        headers: [String: String] = [:], timeout: TimeInterval = 4) async throws -> (Data, Int) {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.httpBody = body
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        do {
            let (data, resp) = try await session.data(for: req)
            return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let e as URLError where e.code == .timedOut {
            throw TVError.timeout
        } catch {
            throw TVError.network(error.localizedDescription)
        }
    }
}

// MARK: - WebSocket

/// Thin async wrapper around URLSessionWebSocketTask.
final class WebSocketClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    var onText: ((String) -> Void)?
    var onClose: ((String?) -> Void)?

    private var session: URLSession!
    private var task: URLSessionWebSocketTask?
    private var openContinuation: CheckedContinuation<Void, Error>?
    private let lock = NSLock()
    private(set) var isOpen = false

    func connect(to url: URL, timeout: TimeInterval = 6) async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = 8 * 1024 * 1024
        self.task = task

        do {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                lock.lock(); openContinuation = c; lock.unlock()
                task.resume()
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                    self?.resumeOpen(with: TVError.timeout)
                }
            }
        } catch {
            task.cancel(with: .goingAway, reason: nil)
            session.invalidateAndCancel()
            throw error
        }
        receiveLoop()
    }

    func send(_ text: String) async throws {
        guard let task, isOpen else { throw TVError.notConnected }
        try await task.send(.string(text))
    }

    func close() {
        isOpen = false
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
    }

    private func resumeOpen(with error: Error?) {
        lock.lock(); let c = openContinuation; openContinuation = nil; lock.unlock()
        if let error { c?.resume(throwing: error) } else { c?.resume() }
    }

    private func receiveLoop() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(.string(let text)):
                self.onText?(text)
                self.receiveLoop()
            case .success(.data(let data)):
                if let text = String(data: data, encoding: .utf8) { self.onText?(text) }
                self.receiveLoop()
            case .success:
                self.receiveLoop()
            case .failure(let error):
                if self.isOpen {
                    self.isOpen = false
                    self.onClose?(error.localizedDescription)
                }
            }
        }
    }

    // Delegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didOpenWithProtocol protocol: String?) {
        isOpen = true
        resumeOpen(with: nil)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        let wasOpen = isOpen
        isOpen = false
        resumeOpen(with: TVError.network("Connection closed (\(closeCode.rawValue))"))
        if wasOpen { onClose?(reason.flatMap { String(data: $0, encoding: .utf8) }) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            resumeOpen(with: TVError.network(error.localizedDescription))
            if isOpen { isOpen = false; onClose?(error.localizedDescription) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        LocalNetworkTrust.shared.urlSession(session, task: task, didReceive: challenge, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        LocalNetworkTrust.shared.urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }
}

// MARK: - Local network info

enum NetworkInfo {
    struct Interface { let address: String; let netmask: String }

    /// The phone's Wi-Fi IPv4 address and netmask.
    static func wifiInterface() -> Interface? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var fallback: Interface?
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  let mask = ifa.ifa_netmask else { continue }
            let flags = Int32(ifa.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let name = String(cString: ifa.ifa_name)
            let iface = Interface(address: ipString(addr), netmask: ipString(mask))
            if name == "en0" { return iface }
            if name.hasPrefix("en"), isPrivateIPv4(iface.address) { fallback = fallback ?? iface }
        }
        return fallback
    }

    private static func ipString(_ sa: UnsafeMutablePointer<sockaddr>) -> String {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
        return String(cString: host)
    }

    static func ipv4ToUInt32(_ s: String) -> UInt32? {
        let parts = s.split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 < 256 }) else { return nil }
        return parts[0] << 24 | parts[1] << 16 | parts[2] << 8 | parts[3]
    }

    static func uint32ToIPv4(_ v: UInt32) -> String {
        "\(v >> 24 & 0xff).\(v >> 16 & 0xff).\(v >> 8 & 0xff).\(v & 0xff)"
    }

    static func isPrivateIPv4(_ host: String) -> Bool {
        guard let v = ipv4ToUInt32(host) else { return host.hasSuffix(".local") }
        let a = v >> 24, b = (v >> 16) & 0xff
        return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 169 && b == 254)
    }

    /// All host addresses in the phone's subnet (capped at a /22 so a scan stays quick).
    static func subnetHosts() -> [String] {
        guard let iface = wifiInterface(),
              let ip = ipv4ToUInt32(iface.address),
              var mask = ipv4ToUInt32(iface.netmask) else { return [] }
        if mask < 0xFFFF_FC00 { mask = 0xFFFF_FF00 }
        let network = ip & mask
        let broadcast = network | ~mask
        guard broadcast > network + 1 else { return [] }
        return (network + 1 ..< broadcast).filter { $0 != ip }.map(uint32ToIPv4)
    }

    static func broadcastAddress() -> String? {
        guard let iface = wifiInterface(),
              let ip = ipv4ToUInt32(iface.address),
              let mask = ipv4ToUInt32(iface.netmask) else { return nil }
        return uint32ToIPv4((ip & mask) | ~mask)
    }
}

// MARK: - Wake-on-LAN

/// Sends a magic packet. Turning TVs **on** over Wi-Fi only works if the TV supports
/// network standby (Samsung "Power On with Mobile", LG "Turn on via Wi-Fi", Android "Network standby").
/// Note: iOS requires the `com.apple.developer.networking.multicast` entitlement for broadcasts.
enum WakeOnLAN {
    static func send(mac: String) -> Bool {
        let hex = mac.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
        guard hex.count == 12 else { return false }
        var macBytes: [UInt8] = []
        var idx = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(idx, offsetBy: 2)
            guard let b = UInt8(hex[idx..<next], radix: 16) else { return false }
            macBytes.append(b); idx = next
        }
        var packet = [UInt8](repeating: 0xFF, count: 6)
        for _ in 0..<16 { packet += macBytes }

        var targets = ["255.255.255.255"]
        if let b = NetworkInfo.broadcastAddress() { targets.append(b) }

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))

        var sent = false
        for target in targets {
            for port: UInt16 in [9, 7] {
                var addr = sockaddr_in()
                addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                addr.sin_family = sa_family_t(AF_INET)
                addr.sin_port = port.bigEndian
                inet_pton(AF_INET, target, &addr.sin_addr)
                let r = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
                if r > 0 { sent = true }
            }
        }
        return sent
    }
}
