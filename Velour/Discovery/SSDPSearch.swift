import Foundation
import Darwin

/// SSDP / UPnP discovery (Roku, Samsung, LG, Vizio all answer).
/// iOS only allows multicast with the `com.apple.developer.networking.multicast` entitlement —
/// without it this returns nothing and we rely on Bonjour + the subnet scan instead.
enum SSDPSearch {
    struct Response {
        let host: String
        let hint: TVBrand?
        let headers: [String: String]
    }

    static let searchTargets = [
        "roku:ecp",
        "urn:samsung.com:device:RemoteControlReceiver:1",
        "urn:lge-com:service:webos-second-screen:1",
        "urn:dial-multiscreen-org:service:dial:1",
    ]

    static func search(duration: TimeInterval = 3) async -> [Response] {
        await Task.detached(priority: .userInitiated) { run(duration: duration) }.value
    }

    private static func run(duration: TimeInterval) -> [Response] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { close(fd) }

        var tv = timeval(tv_sec: 0, tv_usec: 300_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var ttl: UInt8 = 4
        setsockopt(fd, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(1900).bigEndian
        inet_pton(AF_INET, "239.255.255.250", &addr.sin_addr)

        func sendAll() {
            for st in searchTargets {
                let msg = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: \(st)\r\n\r\n"
                let bytes = Array(msg.utf8)
                _ = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, bytes, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
        sendAll()

        var results: [String: Response] = [:]
        let deadline = Date().addingTimeInterval(duration)
        var resent = false
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            if !resent, Date() > deadline.addingTimeInterval(-duration / 2) { sendAll(); resent = true }
            var from = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &buffer, buffer.count, 0, $0, &len)
                }
            }
            guard n > 0 else { continue }
            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &from.sin_addr, &ipBuf, socklen_t(INET_ADDRSTRLEN))
            let host = String(cString: ipBuf)
            let text = String(decoding: buffer[0..<n], as: UTF8.self)
            let headers = parseHeaders(text)
            let hint = classify(headers)
            if let existing = results[host], existing.hint != nil, hint == nil { continue }
            results[host] = Response(host: host, hint: hint, headers: headers)
        }
        return Array(results.values)
    }

    static func parseHeaders(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in text.components(separatedBy: "\r\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).uppercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            out[key] = value
        }
        return out
    }

    static func classify(_ h: [String: String]) -> TVBrand? {
        let st = (h["ST"] ?? "").lowercased()
        let server = (h["SERVER"] ?? "").lowercased()
        if st.contains("roku") || server.contains("roku") { return .roku }
        if st.contains("samsung") || server.contains("samsung") || server.contains("tizen") { return .samsung }
        if st.contains("lge") || server.contains("webos") { return .lg }
        if server.contains("vizio") || server.contains("smartcast") { return .vizio }
        if server.contains("android") { return .androidTV }
        return nil
    }
}
