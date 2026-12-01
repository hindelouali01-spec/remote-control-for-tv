import Foundation

/// Vizio SmartCast TVs — HTTPS REST API on port 7345 (firmware 4+) or 9000 (older).
/// First connection: the TV shows a 4-digit PIN which the user types in the app.
@MainActor
final class VizioController: BaseTVController, TVController {
    let capabilities: TVCapabilities = [.inputs, .powerOnCommand]

    private var port = 7345
    private var pairingToken: Int?
    private var isPlaying = true
    private var tokenKey: String { "\(device.id).authToken" }
    private var base: String { "https://\(device.host):\(port)" }

    private static var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: "velour.vizio.deviceID") { return id }
        let id = "velour-" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: "velour.vizio.deviceID")
        return id
    }

    func connect() async {
        setState(.connecting)
        var reachable = false
        for p in [device.port ?? 7345, 7345, 9000] {
            if let (_, status) = try? await LocalHTTP.request(URL(string: "https://\(device.host):\(p)/state/device/power_mode")!, timeout: 3),
               status > 0 {
                port = p; reachable = true
                if device.port != p { updateDevice { $0.port = p } }
                break
            }
        }
        guard reachable else {
            setState(.failed("Can't reach the Vizio TV. Make sure it's on and on the same Wi-Fi."))
            return
        }

        if Keychain.get(tokenKey) != nil {
            setState(.connected)
            return
        }

        // Start pairing — the TV shows a PIN.
        do {
            let body = try JSONSerialization.data(withJSONObject: ["DEVICE_ID": Self.deviceID, "DEVICE_NAME": Brand.tvClientName] as [String: Any])
            let (data, _) = try await LocalHTTP.request(URL(string: "\(base)/pairing/start")!, method: "PUT", body: body,
                                                        headers: ["Content-Type": "application/json"])
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard let item = json?["ITEM"] as? [String: Any],
                  let token = (item["PAIRING_REQ_TOKEN"] as? Int) ?? Int("\(item["PAIRING_REQ_TOKEN"] ?? "")") else {
                setState(.failed("The TV didn't start pairing. Is it already showing a code? Try again."))
                return
            }
            pairingToken = token
            setState(.awaitingPIN)
        } catch {
            setState(.failed("Pairing couldn't start."))
        }
    }

    func submitPIN(_ pin: String) async {
        guard let pairingToken else { await connect(); return }
        setState(.connecting)
        do {
            let body = try JSONSerialization.data(withJSONObject: [
                "DEVICE_ID": Self.deviceID, "CHALLENGE_TYPE": 1,
                "RESPONSE_VALUE": pin.trimmingCharacters(in: .whitespaces), "PAIRING_REQ_TOKEN": pairingToken,
            ] as [String: Any])
            let (data, _) = try await LocalHTTP.request(URL(string: "\(base)/pairing/pair")!, method: "PUT", body: body,
                                                        headers: ["Content-Type": "application/json"])
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if let token = (json?["ITEM"] as? [String: Any])?["AUTH_TOKEN"] as? String {
                Keychain.set(token, for: tokenKey)
                self.pairingToken = nil
                updateDevice { $0.isPaired = true }
                setState(.connected)
            } else {
                setState(.pinRejected)
            }
        } catch {
            setState(.failed("Pairing failed. Try again."))
        }
    }

    func disconnect() { setState(.disconnected) }

    private func keypress(_ codeset: Int, _ code: Int) async throws {
        guard let token = Keychain.get(tokenKey) else { throw TVError.notConnected }
        let body = try JSONSerialization.data(withJSONObject: [
            "KEYLIST": [["CODESET": codeset, "CODE": code, "ACTION": "KEYPRESS"] as [String: Any]],
        ] as [String: Any])
        let (_, status) = try await LocalHTTP.request(URL(string: "\(base)/key_command/")!, method: "PUT", body: body,
                                                      headers: ["Content-Type": "application/json", "AUTH": token])
        if status == 403 {
            Keychain.set(nil, for: tokenKey)
            setState(.failed("The TV forgot this phone. Connect again to re-pair."))
            throw TVError.pairingRejected
        }
    }

    func send(_ key: RemoteKey) async throws {
        if key == .playPause {
            isPlaying.toggle()
            try await keypress(2, isPlaying ? 3 : 2)
            return
        }
        guard let (codeset, code) = Self.code(key) else { throw TVError.unsupported("This button") }
        try await keypress(codeset, code)
    }

    func fetchInputs() async throws -> [TVInputSource] {
        guard let token = Keychain.get(tokenKey) else { return [] }
        let (data, _) = try await LocalHTTP.request(
            URL(string: "\(base)/menu_native/dynamic/tv_settings/devices/name_input")!, headers: ["AUTH": token])
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = json?["ITEMS"] as? [[String: Any]] ?? []
        return items.compactMap { i in
            guard let name = i["NAME"] as? String else { return nil }
            let label = (i["VALUE"] as? [String: Any])?["NAME"] as? String
            return TVInputSource(id: name, name: (label?.isEmpty == false ? label! : name))
        }
    }

    func switchInput(_ input: TVInputSource) async throws {
        guard let token = Keychain.get(tokenKey) else { throw TVError.notConnected }
        let (data, _) = try await LocalHTTP.request(
            URL(string: "\(base)/menu_native/dynamic/tv_settings/devices/current_input")!, headers: ["AUTH": token])
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let hash = ((json?["ITEMS"] as? [[String: Any]])?.first?["HASHVAL"]) ?? 0
        let body = try JSONSerialization.data(withJSONObject: ["REQUEST": "MODIFY", "VALUE": input.id, "HASHVAL": hash] as [String: Any])
        try await LocalHTTP.request(URL(string: "\(base)/menu_native/dynamic/tv_settings/devices/current_input")!,
                                    method: "PUT", body: body,
                                    headers: ["Content-Type": "application/json", "AUTH": token])
    }

    /// (CODESET, CODE) pairs from the SmartCast API.
    static func code(_ key: RemoteKey) -> (Int, Int)? {
        switch key {
        case .power: return (11, 2)
        case .powerOn: return (11, 1)
        case .powerOff: return (11, 0)
        case .down: return (3, 0)
        case .left: return (3, 1)
        case .ok, .enter: return (3, 2)
        case .right: return (3, 7)
        case .up: return (3, 8)
        case .back, .backspace: return (4, 0)
        case .home: return (4, 3)
        case .info: return (4, 6)
        case .menu, .settings: return (4, 8)
        case .exit: return (9, 0)
        case .volumeDown: return (5, 0)
        case .volumeUp: return (5, 1)
        case .mute: return (5, 4)
        case .channelDown: return (8, 0)
        case .channelUp: return (8, 1)
        case .input: return (7, 1)
        case .fastForward, .next: return (2, 0)
        case .rewind, .previous: return (2, 1)
        case .pause, .stop: return (2, 2)
        case .play: return (2, 3)
        default: return nil
        }
    }
}
