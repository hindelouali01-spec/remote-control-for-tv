import Foundation

/// LG webOS Smart TVs. SSAP over WebSocket:
///   wss://TV:3001  (firmware from ~2022 requires the secure port)
///   ws://TV:3000   (older firmware)
/// Navigation keys and the pointer go through a second "pointer input" socket.
/// First connection shows a prompt on the TV; the returned client-key is stored in the Keychain.
@MainActor
final class LGController: BaseTVController, TVController {
    let capabilities: TVCapabilities = [.text, .apps, .inputs, .pointer, .wakeOnLAN]

    private let socket = WebSocketClient()
    private let pointer = WebSocketClient()
    private var pointerReady = false
    private var nextID = 0
    private var pending: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private var registerWaiter: CheckedContinuation<Bool, Never>?
    private var attempt = 0
    private var isPlaying = true

    private var keyKey: String { "\(device.id).clientKey" }

    func connect() async {
        resolveRegister(false)
        socket.close(); pointer.close(); pointerReady = false
        failAllPending()
        setState(.connecting)

        socket.onText = { [weak self] t in Task { @MainActor in self?.handle(t) } }
        socket.onClose = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.failAllPending()
                if self.state == .connected { self.setState(.failed("Connection to the TV was lost.")) }
            }
        }

        // Prefer the secure port, fall back to the legacy one.
        var opened = false
        let candidates: [(String, Int)] = device.port == 3000
            ? [("ws", 3000), ("wss", 3001)]
            : [("wss", 3001), ("ws", 3000)]
        for (scheme, port) in candidates {
            if (try? await socket.connect(to: URL(string: "\(scheme)://\(device.host):\(port)")!, timeout: 4)) != nil {
                opened = true
                if device.port != port { updateDevice { $0.port = port } }
                break
            }
        }
        guard opened else {
            setState(.failed("Can't reach the LG TV. Make sure it's on and “LG Connect Apps” is enabled."))
            return
        }

        // Register (pair).
        let clientKey = Keychain.get(keyKey)
        var payload: [String: Any] = [
            "forcePairing": false,
            "pairingType": "PROMPT",
            "manifest": LGManifest.manifest,
        ]
        if let clientKey { payload["client-key"] = clientKey }
        let msg: [String: Any] = ["type": "register", "id": "register_0", "payload": payload]
        do { try await socket.send(SamsungController.json(msg)) } catch {
            setState(.failed("The TV closed the connection.")); return
        }

        attempt += 1
        let thisAttempt = attempt
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            registerWaiter = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard let self, self.attempt == thisAttempt else { return }
                self.resolveRegister(false)
            }
        }
        guard ok else {
            socket.close()
            if case .failed = state {} else {
                setState(.failed("No answer from the TV. Accept the prompt on the TV screen."))
            }
            return
        }

        await openPointerSocket()
        setState(.connected)
        Task { await self.learnDeviceInfo() }
    }

    func disconnect() {
        resolveRegister(false)
        socket.close(); pointer.close(); pointerReady = false
        failAllPending()
        setState(.disconnected)
    }

    private func resolveRegister(_ v: Bool) {
        let c = registerWaiter
        registerWaiter = nil
        c?.resume(returning: v)
    }

    private func failAllPending() {
        let all = pending
        pending = [:]
        for (_, c) in all { c.resume(throwing: TVError.notConnected) }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let type = json["type"] as? String
        let id = json["id"] as? String ?? ""
        let payload = json["payload"] as? [String: Any] ?? [:]

        if id == "register_0" {
            switch type {
            case "registered":
                if let key = payload["client-key"] as? String { Keychain.set(key, for: keyKey) }
                resolveRegister(true)
            case "response":
                if (payload["pairingType"] as? String) == "PROMPT" { setState(.awaitingApprovalOnTV) }
            case "error":
                Keychain.set(nil, for: keyKey)
                setState(.failed("The TV rejected the pairing. Try again and choose Accept."))
                resolveRegister(false)
            default: break
            }
            return
        }

        guard let c = pending.removeValue(forKey: id) else { return }
        if type == "error" {
            c.resume(throwing: TVError.protocolError(json["error"] as? String ?? "TV error"))
        } else if (payload["returnValue"] as? Bool) == false {
            c.resume(throwing: TVError.protocolError(payload["errorText"] as? String ?? "The TV refused the command"))
        } else {
            c.resume(returning: payload)
        }
    }

    @discardableResult
    private func request(_ uri: String, _ payload: [String: Any]? = nil) async throws -> [String: Any] {
        guard socket.isOpen else { throw TVError.notConnected }
        nextID += 1
        let id = "req_\(nextID)"
        var msg: [String: Any] = ["id": id, "type": "request", "uri": uri]
        if let payload { msg["payload"] = payload }
        let text = SamsungController.json(msg)
        return try await withCheckedThrowingContinuation { c in
            pending[id] = c
            Task { @MainActor [weak self] in
                guard let self else { return }
                do { try await self.socket.send(text) } catch {
                    self.pending.removeValue(forKey: id)?.resume(throwing: error)
                    return
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                self.pending.removeValue(forKey: id)?.resume(throwing: TVError.timeout)
            }
        }
    }

    // MARK: Pointer socket

    private func openPointerSocket() async {
        guard let payload = try? await request("ssap://com.webos.service.networkinput/getPointerInputSocket"),
              let path = payload["socketPath"] as? String else { return }
        var urls: [String] = [path]
        // Newer firmware only accepts the pointer socket on the secure port; older (e.g. 2019 webOS 4.5)
        // only on the path it returns. Try the one matching the main connection first.
        if path.hasPrefix("ws://") {
            let secure = path.replacingOccurrences(of: "ws://", with: "wss://")
                             .replacingOccurrences(of: ":3000/", with: ":3001/")
            if device.port == 3000 { urls.append(secure) } else { urls.insert(secure, at: 0) }
        }
        pointer.onClose = { [weak self] _ in Task { @MainActor in self?.pointerReady = false } }
        for u in urls {
            guard let url = URL(string: u) else { continue }
            if (try? await pointer.connect(to: url, timeout: 4)) != nil { pointerReady = true; return }
        }
    }

    private func pointerSend(_ text: String) async throws {
        if !pointerReady { await openPointerSocket() }
        guard pointerReady else { throw TVError.unsupported("Navigation") }
        do {
            try await pointer.send(text)
        } catch {
            pointerReady = false
            await openPointerSocket()
            guard pointerReady else { throw error }
            try await pointer.send(text)
        }
    }

    private func button(_ name: String) async throws {
        try await pointerSend("type:button\nname:\(name)\n\n")
    }

    // MARK: TVController

    func send(_ key: RemoteKey) async throws {
        try requireConnected()
        if let d = key.digit { try await button("\(d)"); return }
        switch key {
        case .up: try await button("UP")
        case .down: try await button("DOWN")
        case .left: try await button("LEFT")
        case .right: try await button("RIGHT")
        case .ok, .enter: try await button("ENTER")
        case .back: try await button("BACK")
        case .exit: try await button("EXIT")
        case .home: try await button("HOME")
        case .menu, .settings: try await button("MENU")
        case .info: try await button("INFO")
        case .guide: try await button("GUIDE")
        case .mute: try await button("MUTE")
        case .volumeUp: try await request("ssap://audio/volumeUp")
        case .volumeDown: try await request("ssap://audio/volumeDown")
        case .channelUp: try await request("ssap://tv/channelUp")
        case .channelDown: try await request("ssap://tv/channelDown")
        case .play: try await request("ssap://media.controls/play")
        case .pause: try await request("ssap://media.controls/pause")
        case .playPause:
            isPlaying.toggle()
            try await request(isPlaying ? "ssap://media.controls/play" : "ssap://media.controls/pause")
        case .stop: try await request("ssap://media.controls/stop")
        case .rewind, .previous: try await request("ssap://media.controls/rewind")
        case .fastForward, .next: try await request("ssap://media.controls/fastForward")
        case .power, .powerOff: try await request("ssap://system/turnOff")
        case .input: try await button("MENU")
        case .search: try await request("ssap://system.launcher/launch", ["id": "com.webos.app.voice"])
        case .backspace: try await request("ssap://com.webos.service.ime/deleteCharacters", ["count": 1])
        default: throw TVError.unsupported("This button")
        }
    }

    func sendText(_ text: String) async throws {
        try requireConnected()
        try await request("ssap://com.webos.service.ime/insertText", ["text": text, "replace": 0])
    }

    func fetchApps() async throws -> [TVApp] {
        try requireConnected()
        let p = try await request("ssap://com.webos.applicationManager/listLaunchPoints")
        let list = p["launchPoints"] as? [[String: Any]] ?? []
        return list.compactMap { a in
            guard let id = a["id"] as? String, let title = a["title"] as? String else { return nil }
            let icon = (a["largeIcon"] as? String) ?? (a["icon"] as? String)
            return TVApp(id: id, name: title, iconURL: icon.flatMap(URL.init(string:)))
        }
    }

    func launch(_ app: TVApp) async throws {
        try requireConnected()
        try await request("ssap://system.launcher/launch", ["id": app.id])
    }

    func fetchInputs() async throws -> [TVInputSource] {
        try requireConnected()
        let p = try await request("ssap://tv/getExternalInputList")
        let list = p["devices"] as? [[String: Any]] ?? []
        return list.compactMap { d in
            guard let id = d["id"] as? String else { return nil }
            return TVInputSource(id: id, name: (d["label"] as? String) ?? id)
        }
    }

    func switchInput(_ input: TVInputSource) async throws {
        try requireConnected()
        try await request("ssap://tv/switchInput", ["inputId": input.id])
    }

    func movePointer(dx: Double, dy: Double) async throws {
        try await pointerSend("type:move\ndx:\(Int(dx.rounded()))\ndy:\(Int(dy.rounded()))\ndown:0\n\n")
    }

    func pointerClick() async throws {
        try await pointerSend("type:click\n\n")
    }

    func scroll(dy: Double) async throws {
        try await pointerSend("type:scroll\ndx:0\ndy:\(Int(dy.rounded()))\n\n")
    }

    private func learnDeviceInfo() async {
        if let info = try? await request("ssap://system/getSystemInfo"),
           let model = info["modelName"] as? String {
            updateDevice { $0.model = model }
        }
        if let conn = try? await request("ssap://com.webos.service.connectionmanager/getinfo") {
            let wifi = (conn["wifiInfo"] as? [String: Any])?["macAddress"] as? String
            let wired = (conn["wiredInfo"] as? [String: Any])?["macAddress"] as? String
            if let mac = wired ?? wifi, !mac.isEmpty { updateDevice { $0.macAddress = mac } }
        }
    }
}

/// The well-known signed manifest used by LG's own remote apps and open-source clients
/// (lgtv2, pywebostv, aiowebostv). The TV validates the signature.
enum LGManifest {
    static let manifest: [String: Any] = [
        "manifestVersion": 1,
        "appVersion": "1.1",
        "signed": [
            "created": "20140509",
            "appId": "com.lge.test",
            "vendorId": "com.lge",
            "localizedAppNames": ["": "LG Remote App", "ko-KR": "리모컨 앱", "zxx-XX": "ЛГ Rэмotэ AПП"],
            "localizedVendorNames": ["": "LG Electronics"],
            "permissions": [
                "TEST_SECURE", "CONTROL_INPUT_TEXT", "CONTROL_MOUSE_AND_KEYBOARD", "READ_INSTALLED_APPS",
                "READ_LGE_SDX", "READ_NOTIFICATIONS", "SEARCH", "WRITE_SETTINGS", "WRITE_NOTIFICATION_ALERT",
                "CONTROL_POWER", "READ_CURRENT_CHANNEL", "READ_RUNNING_APPS", "READ_UPDATE_INFO",
                "UPDATE_FROM_REMOTE_APP", "READ_LGE_TV_INPUT_EVENTS", "READ_TV_CURRENT_TIME",
            ],
            "serial": "2f930e2d2cfe083771f68e4fe7bb07",
        ] as [String: Any],
        "permissions": [
            "LAUNCH", "LAUNCH_WEBAPP", "APP_TO_APP", "CLOSE", "TEST_OPEN", "TEST_PROTECTED", "CONTROL_AUDIO",
            "CONTROL_DISPLAY", "CONTROL_INPUT_JOYSTICK", "CONTROL_INPUT_MEDIA_RECORDING",
            "CONTROL_INPUT_MEDIA_PLAYBACK", "CONTROL_INPUT_TV", "CONTROL_POWER", "READ_APP_STATUS",
            "READ_CURRENT_CHANNEL", "READ_INPUT_DEVICE_LIST", "READ_NETWORK_STATE", "READ_RUNNING_APPS",
            "READ_TV_CHANNEL_LIST", "WRITE_NOTIFICATION_TOAST", "READ_POWER_STATE", "READ_COUNTRY_INFO",
            "READ_SETTINGS", "CONTROL_TV_SCREEN", "CONTROL_TV_STANBY", "CONTROL_FAVORITE_GROUP",
            "CONTROL_USER_INFO", "CHECK_BLUETOOTH_DEVICE", "CONTROL_BLUETOOTH", "CONTROL_TIMER_INFO",
            "STB_INTERNAL_CONNECTION", "CONTROL_RECORDING", "READ_RECORDING_STATE", "WRITE_RECORDING_LIST",
            "READ_RECORDING_LIST", "READ_RECORDING_SCHEDULE", "WRITE_RECORDING_SCHEDULE",
            "READ_STORAGE_DEVICE_LIST", "READ_TV_PROGRAM_INFO", "CONTROL_BOX_CHANNEL",
            "READ_TV_ACR_AUTH_TOKEN", "READ_TV_CONTENT_STATE", "READ_TV_CURRENT_TIME",
            "ADD_LAUNCHER_CHANNEL", "SET_CHANNEL_SKIP", "RELEASE_CHANNEL_SKIP", "CONTROL_CHANNEL_BLOCK",
            "DELETE_SELECT_CHANNEL", "CONTROL_CHANNEL_GROUP", "SCAN_TV_CHANNELS", "CONTROL_TV_POWER",
            "CONTROL_WOL",
        ],
        "signatures": [[
            "signatureVersion": 1,
            "signature": "eyJhbGdvcml0aG0iOiJSU0EtU0hBMjU2Iiwia2V5SWQiOiJ0ZXN0LXNpZ25pbmctY2VydCIsInNpZ25hdHVyZVZlcnNpb24iOjF9.hrVRgjCwXVvE2OOSpDZ58hR+59aFNwYDyjQgKk3auukd7pcegmE2CzPCa0bJ0ZsRAcKkCTJrWo5iDzNhMBWRyaMOv5zWSrthlf7G128qvIlpMT0YNY+n/FaOHE73uLrS/g7swl3/qH/BGFG2Hu4RlL48eb3lLKqTt2xKHdCs6Cd4RMfJPYnzgvI4BNrFUKsjkcu+WD4OO2A27Pq1n50cMchmcaXadJhGrOqH5YmHdOCj5NSHzJYrsW0HPlpuAx/ECMeIZYDh6RMqaFM2DXzdKX9NmmyqzJ3o/0lkk/N97gfVRLW5hA29yeAwaCViZNCP8iC9aO0q9fQojoa7NQnAtw==",
        ] as [String: Any]],
    ]
}
