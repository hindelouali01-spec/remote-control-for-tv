import Foundation
import Network

/// Given an IP address, works out which kind of TV (if any) is there.
enum TVProbe {
    /// Quick TCP check — true if something accepts connections on the port.
    static func isOpen(host: String, port: UInt16, timeout: TimeInterval = 0.8) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let params = NWParameters.tcp
            if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
                tcp.connectionTimeout = max(1, Int(timeout.rounded(.up)))
            }
            let conn = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: params)
            let queue = DispatchQueue(label: "probe.\(host).\(port)")
            var done = false
            let finish: (Bool) -> Void = { ok in
                guard !done else { return }
                done = true
                conn.cancel()
                c.resume(returning: ok)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting, .cancelled: finish(false)
                default: break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }

    /// Identifies a TV at `host`. `hint` (from SSDP/Bonjour) lets us skip probes.
    static func identify(host: String, hint: TVBrand? = nil, nameHint: String? = nil) async -> TVDevice? {
        let defaultOrder: [TVBrand] = [.roku, .samsung, .vizio, .lg, .androidTV]
        var order = defaultOrder
        if let hint {
            order = [hint] + defaultOrder.filter { $0 != hint }
        }
        for brand in order {
            if let d = await check(brand, host: host, nameHint: nameHint) { return d }
        }
        return nil
    }

    private static func check(_ brand: TVBrand, host: String, nameHint: String?) async -> TVDevice? {
        switch brand {
        case .roku:
            guard await isOpen(host: host, port: 8060),
                  let (data, status) = try? await LocalHTTP.request(URL(string: "http://\(host):8060/query/device-info")!, timeout: 2),
                  status == 200 else { return nil }
            let info = SimpleXML.flatValues(data)
            let name = info["user-device-name"] ?? info["friendly-device-name"] ?? nameHint ?? "Roku"
            return TVDevice(brand: .roku, host: host, name: name, model: info["model-name"],
                            macAddress: info["wifi-mac"] ?? info["ethernet-mac"])

        case .samsung:
            guard await isOpen(host: host, port: 8001),
                  let (data, status) = try? await LocalHTTP.request(URL(string: "http://\(host):8001/api/v2/")!, timeout: 2),
                  status == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let info = json["device"] as? [String: Any] ?? [:]
            let type = (info["type"] as? String) ?? (json["type"] as? String) ?? ""
            guard type.localizedCaseInsensitiveContains("samsung") || info["modelName"] != nil else { return nil }
            let raw = (info["name"] as? String) ?? (json["name"] as? String) ?? nameHint ?? "Samsung TV"
            return TVDevice(brand: .samsung, host: host, name: raw.replacingOccurrences(of: "[TV] ", with: ""),
                            model: info["modelName"] as? String, macAddress: info["wifiMac"] as? String)

        case .vizio:
            for port in [7345, 9000] {
                guard await isOpen(host: host, port: UInt16(port)) else { continue }
                if let (data, status) = try? await LocalHTTP.request(
                    URL(string: "https://\(host):\(port)/state/device/power_mode")!, timeout: 2),
                   status > 0, String(data: data, encoding: .utf8)?.contains("STATUS") == true {
                    return TVDevice(brand: .vizio, host: host, name: nameHint ?? "Vizio TV", port: port)
                }
            }
            return nil

        case .lg:
            // webOS second-screen service.
            let secure = await isOpen(host: host, port: 3001)
            var legacy = false
            if !secure { legacy = await isOpen(host: host, port: 3000) }
            guard secure || legacy else { return nil }
            // Make sure it's not an Android TV that also exposes 3000 (rare): Android has 6466.
            if await isOpen(host: host, port: 6466, timeout: 0.5) { return nil }
            return TVDevice(brand: .lg, host: host, name: nameHint ?? "LG TV", port: secure ? 3001 : 3000)

        case .androidTV:
            guard await isOpen(host: host, port: 6466) else { return nil }
            return TVDevice(brand: .androidTV, host: host, name: nameHint ?? "Smart TV")
        }
    }
}
