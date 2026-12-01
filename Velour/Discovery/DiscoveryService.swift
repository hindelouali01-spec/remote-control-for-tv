import Foundation
import Network
import Observation

/// Finds TVs on the Wi-Fi network using three methods at once:
/// 1. Bonjour (Android TV advertises _androidtvremote2._tcp; AirPlay / Cast give us candidate IPs)
/// 2. SSDP (needs the multicast entitlement)
/// 3. A quick scan of the local subnet on each brand's control port — works with no entitlement.
@Observable
@MainActor
final class DiscoveryService {
    private(set) var found: [TVDevice] = []
    private(set) var isScanning = false
    private(set) var progress: Double = 0

    private var browsers: [NWBrowser] = []
    private var probed: Set<String> = []
    private var scanTask: Task<Void, Never>?

    private static let bonjourTypes: [(String, TVBrand?)] = [
        ("_androidtvremote2._tcp", .androidTV),
        ("_googlecast._tcp", nil),
        ("_airplay._tcp", nil),
    ]

    func start() {
        stop()
        found = []; probed = []; progress = 0
        isScanning = true
        startBonjour()
        scanTask = Task { [weak self] in
            guard let self else { return }
            async let ssdp: Void = self.runSSDP()
            async let subnet: Void = self.runSubnetScan()
            _ = await (ssdp, subnet)
            self.isScanning = false
            self.progress = 1
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            self.stopBonjour()
        }
    }

    func stop() {
        scanTask?.cancel(); scanTask = nil
        stopBonjour()
        isScanning = false
    }

    /// Manual entry: the user typed an IP address.
    func identify(host: String) async -> TVDevice? {
        let h = host.trimmingCharacters(in: .whitespaces)
        guard let d = await TVProbe.identify(host: h) else { return nil }
        add(d)
        return d
    }

    private func add(_ device: TVDevice) {
        if let i = found.firstIndex(where: { $0.host == device.host }) {
            // Prefer a more specific name than the placeholder.
            if found[i].name.hasSuffix(" TV") && !device.name.hasSuffix(" TV") { found[i].name = device.name }
            return
        }
        found.append(device)
        found.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func probe(_ host: String, hint: TVBrand? = nil, name: String? = nil) async {
        guard !probed.contains(host) else {
            // Already probed — but a better name may have just arrived.
            if let name, let i = found.firstIndex(where: { $0.host == host }), found[i].name.hasSuffix(" TV") {
                found[i].name = name
            }
            return
        }
        probed.insert(host)
        if let d = await TVProbe.identify(host: host, hint: hint, nameHint: name) { add(d) }
    }

    // MARK: SSDP

    private func runSSDP() async {
        let responses = await SSDPSearch.search(duration: 3)
        await withTaskGroup(of: Void.self) { group in
            for r in responses {
                group.addTask { await self.probe(r.host, hint: r.hint) }
            }
        }
    }

    // MARK: Subnet scan

    private func runSubnetScan() async {
        let hosts = NetworkInfo.subnetHosts()
        guard !hosts.isEmpty else { return }
        let ports: [UInt16] = [8060, 8001, 6466, 3001, 3000, 7345]
        let batch = 48
        var index = 0
        while index < hosts.count, !Task.isCancelled {
            let slice = hosts[index..<min(index + batch, hosts.count)]
            await withTaskGroup(of: Void.self) { group in
                for host in slice where !probed.contains(host) {
                    group.addTask {
                        // Any control port open? Then identify properly.
                        for port in ports {
                            if await TVProbe.isOpen(host: host, port: port, timeout: 0.6) {
                                await self.probe(host)
                                return
                            }
                        }
                    }
                }
            }
            index += batch
            progress = Double(index) / Double(hosts.count)
        }
    }

    // MARK: Bonjour

    private func startBonjour() {
        for (type, hint) in Self.bonjourTypes {
            let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                for result in results {
                    guard case let .service(name, _, _, _) = result.endpoint else { continue }
                    Self.resolve(result.endpoint) { host in
                        guard let host else { return }
                        Task { @MainActor in
                            await self?.probe(host, hint: hint, name: Self.cleanName(name))
                        }
                    }
                }
            }
            browser.start(queue: .main)
            browsers.append(browser)
        }
    }

    private func stopBonjour() {
        browsers.forEach { $0.cancel() }
        browsers = []
    }

    /// Resolves a Bonjour endpoint to an IPv4 address by briefly connecting to it.
    nonisolated private static func resolve(_ endpoint: NWEndpoint, completion: @escaping (String?) -> Void) {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wifi
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let conn = NWConnection(to: endpoint, using: params)
        let queue = DispatchQueue(label: "bonjour.resolve")
        var done = false
        let finish: (String?) -> Void = { host in
            guard !done else { return }
            done = true
            conn.cancel()
            completion(host)
        }
        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if case let .hostPort(host, _) = conn.currentPath?.remoteEndpoint {
                    switch host {
                    case .ipv4(let a): finish("\(a)".components(separatedBy: "%").first)
                    case .name(let n, _): finish(n)
                    default: finish(nil)
                    }
                } else { finish(nil) }
            case .failed, .cancelled: finish(nil)
            default: break
            }
        }
        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 4) { finish(nil) }
    }

    /// AirPlay names look like "Living Room TV" or "[TV] Samsung 7 Series"; Cast names can carry IDs.
    nonisolated private static func cleanName(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "[TV] ", with: "")
        if let at = s.firstIndex(of: "@") { s = String(s[s.index(after: at)...]) }
        return s.trimmingCharacters(in: .whitespaces)
    }
}
