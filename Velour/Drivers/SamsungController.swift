import Foundation

/// Samsung Tizen Smart TVs (2016+). WebSocket remote API:
///   ws://TV:8001/api/v2/channels/samsung.remote.control   (2016–2017)
///   wss://TV:8002/api/v2/channels/samsung.remote.control  (2018+, token auth, self-signed cert)
/// First connection shows an "Allow" prompt on the TV; the token it returns is saved in the Keychain.
@MainActor
final class SamsungController: BaseTVController, TVController {
    let capabilities: TVCapabilities = [.text, .apps, .inputs, .wakeOnLAN]

    private let socket = WebSocketClient()
    private var connectWaiter: CheckedContinuation<Bool, Never>?
    private var attempt = 0
    private var appsWaiter: CheckedContinuation<[TVApp], Never>?
    private var isPlaying = true
    private let clientName = Data(Brand.tvClientName.utf8).base64EncodedString()

    private var tokenKey: String { "\(device.id).token" }

    func connect() async {
        resolveConnect(false)
        socket.close()
        setState(.connecting)

        // 1. Ask the TV what it supports.
        var secure = true
        do {
            let (data, status) = try await LocalHTTP.request(URL(string: "http://\(device.host):8001/api/v2/")!)
            guard status == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                setState(.failed("This doesn't look like a Samsung Smart TV."))
                return
            }
            let info = json["device"] as? [String: Any] ?? [:]
            secure = (info["TokenAuthSupport"] as? String) != "false"
            updateDevice { d in
                if let model = info["modelName"] as? String { d.model = model }
                if let mac = info["wifiMac"] as? String, !mac.isEmpty { d.macAddress = mac }
                if d.name.isEmpty, let name = (info["name"] as? String) ?? (json["name"] as? String) {
                    d.name = name.replacingOccurrences(of: "[TV] ", with: "")
                }
            }
        } catch {
            setState(.failed("Can't reach the TV. Make sure it's on and on the same Wi-Fi."))
            return
        }

        // 2. Open the remote-control channel.
        var urlString = secure
            ? "wss://\(device.host):8002/api/v2/channels/samsung.remote.control?name=\(clientName)"
            : "ws://\(device.host):8001/api/v2/channels/samsung.remote.control?name=\(clientName)"
        let token = Keychain.get(tokenKey)
        if secure, let token { urlString += "&token=\(token)" }

        socket.onText = { [weak self] text in Task { @MainActor in self?.handle(text) } }
        socket.onClose = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state == .connected else { return }
                self.setState(.failed("Connection to the TV was lost."))
            }
        }

        do {
            try await socket.connect(to: URL(string: urlString)!, timeout: 6)
        } catch {
            setState(.failed("The TV refused the connection. Is “Access notification” blocked in TV settings?"))
            return
        }

        if token == nil { setState(.awaitingApprovalOnTV) }

        // 3. Wait for ms.channel.connect (arrives immediately with a valid token,
        //    or after the user presses Allow on the TV).
        attempt += 1
        let thisAttempt = attempt
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            connectWaiter = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 35_000_000_000)
                guard let self, self.attempt == thisAttempt else { return }
                self.resolveConnect(false)
            }
        }
        if ok {
            setState(.connected)
        } else if state != .connected {
            socket.close()
            if case .failed = state {} else {
                setState(.failed("No answer from the TV. Press Allow when the prompt appears."))
            }
        }
    }

    private func resolveConnect(_ value: Bool) {
        let c = connectWaiter
        connectWaiter = nil
        c?.resume(returning: value)
    }

    func disconnect() {
        socket.close()
        resolveConnect(false)
        setState(.disconnected)
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = json["event"] as? String else { return }
        switch event {
        case "ms.channel.connect":
            if let d = json["data"] as? [String: Any], let token = d["token"] as? String {
                Keychain.set(token, for: tokenKey)
            }
            resolveConnect(true)
        case "ms.channel.unauthorized":
            Keychain.set(nil, for: tokenKey)
            setState(.failed("The TV denied access. Allow \(Brand.shortName) in TV Settings › General › External Device Manager › Device Connection Manager."))
            resolveConnect(false)
        case "ms.channel.timeOut":
            resolveConnect(false)
        case "ed.installedApp.get":
            let list = ((json["data"] as? [String: Any])?["data"] as? [[String: Any]]) ?? []
            let apps = list.compactMap { a -> TVApp? in
                guard let id = a["appId"] as? String, let name = a["name"] as? String else { return nil }
                return TVApp(id: id, name: name, iconURL: nil)
            }
            appsWaiter?.resume(returning: apps)
            appsWaiter = nil
        default:
            break
        }
    }

    // MARK: Commands

    private func sendKey(_ code: String, cmd: String = "Click") async throws {
        try requireConnected()
        let payload: [String: Any] = [
            "method": "ms.remote.control",
            "params": ["Cmd": cmd, "DataOfCmd": code, "Option": "false", "TypeOfRemote": "SendRemoteKey"],
        ]
        try await socket.send(Self.json(payload))
    }

    func send(_ key: RemoteKey) async throws {
        if key == .playPause {
            isPlaying.toggle()
            try await sendKey(isPlaying ? "KEY_PLAY" : "KEY_PAUSE")
            return
        }
        guard let code = Self.keyCode(key) else { throw TVError.unsupported("This button") }
        try await sendKey(code)
    }

    func sendText(_ text: String) async throws {
        try requireConnected()
        let b64 = Data(text.utf8).base64EncodedString()
        try await socket.send(Self.json([
            "method": "ms.remote.control",
            "params": ["Cmd": b64, "DataOfCmd": "base64", "TypeOfRemote": "SendInputString"],
        ]))
        try await socket.send(Self.json([
            "method": "ms.remote.control",
            "params": ["TypeOfRemote": "SendInputEnd"],
        ]))
    }

    func fetchApps() async throws -> [TVApp] {
        try requireConnected()
        try await socket.send(Self.json([
            "method": "ms.channel.emit",
            "params": ["event": "ed.installedApp.get", "to": "host"],
        ]))
        let apps = await withCheckedContinuation { (c: CheckedContinuation<[TVApp], Never>) in
            appsWaiter = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                self?.appsWaiter?.resume(returning: [])
                self?.appsWaiter = nil
            }
        }
        if !apps.isEmpty { return apps }
        return await probeKnownApps()
    }

    /// Newer firmware no longer lists apps over the socket, so probe well-known app IDs over REST.
    private func probeKnownApps() async -> [TVApp] {
        let known: [(String, String)] = [
            ("3201907018807", "Netflix"), ("111299001912", "YouTube"),
            ("3201910019365", "Prime Video"), ("3201901017640", "Disney+"),
            ("3201807016597", "Apple TV"), ("3201606009684", "Spotify"),
        ]
        var found: [TVApp] = []
        for (id, name) in known {
            if let (_, status) = try? await LocalHTTP.request(
                URL(string: "http://\(device.host):8001/api/v2/applications/\(id)")!, timeout: 2),
               status == 200 {
                found.append(TVApp(id: id, name: name, iconURL: nil))
            }
        }
        return found
    }

    func launch(_ app: TVApp) async throws {
        try requireConnected()
        try await socket.send(Self.json([
            "method": "ms.channel.emit",
            "params": ["event": "ed.apps.launch", "to": "host",
                       "data": ["appId": app.id, "action_type": "DEEP_LINK"]] as [String: Any],
        ]))
        // Belt and braces: the REST endpoint works on models where the socket event doesn't.
        _ = try? await LocalHTTP.request(
            URL(string: "http://\(device.host):8001/api/v2/applications/\(app.id)")!, method: "POST", timeout: 3)
    }

    func fetchInputs() async throws -> [TVInputSource] {
        [TVInputSource(id: "KEY_SOURCE", name: "Source")] +
            (1...4).map { TVInputSource(id: "KEY_HDMI\($0)", name: "HDMI \($0)") }
    }

    func switchInput(_ input: TVInputSource) async throws {
        try await sendKey(input.id)
    }

    static func keyCode(_ key: RemoteKey) -> String? {
        if let d = key.digit { return "KEY_\(d)" }
        switch key {
        case .power, .powerOff: return "KEY_POWER"
        case .powerOn: return nil
        case .up: return "KEY_UP"
        case .down: return "KEY_DOWN"
        case .left: return "KEY_LEFT"
        case .right: return "KEY_RIGHT"
        case .ok, .enter: return "KEY_ENTER"
        case .back: return "KEY_RETURN"
        case .exit: return "KEY_EXIT"
        case .home: return "KEY_HOME"
        case .menu, .settings: return "KEY_MENU"
        case .info: return "KEY_INFO"
        case .guide: return "KEY_GUIDE"
        case .search: return nil
        case .volumeUp: return "KEY_VOLUP"
        case .volumeDown: return "KEY_VOLDOWN"
        case .mute: return "KEY_MUTE"
        case .channelUp: return "KEY_CHUP"
        case .channelDown: return "KEY_CHDOWN"
        case .play: return "KEY_PLAY"
        case .pause: return "KEY_PAUSE"
        case .playPause: return "KEY_PLAY"
        case .stop: return "KEY_STOP"
        case .rewind: return "KEY_REWIND"
        case .fastForward: return "KEY_FF"
        case .next: return "KEY_FF"
        case .previous: return "KEY_REWIND"
        case .input: return "KEY_SOURCE"
        case .backspace: return "KEY_RETURN"
        default: return nil
        }
    }

    static func json(_ obj: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
