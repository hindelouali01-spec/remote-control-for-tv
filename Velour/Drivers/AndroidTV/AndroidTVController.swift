import Foundation
import Security

/// Android TV / Google TV — "Android TV Remote Service" protocol v2 (the one Google's own
/// Google TV app uses). Covers Sony Bravia, TCL, Hisense, Philips, Sharp, Xiaomi, Nvidia Shield,
/// Chromecast with Google TV and every other TV running Android TV 9+ / Google TV.
///
///  • Pairing:  TLS on port 6467, protobuf "polo" messages, user types the 6-character code shown on TV.
///  • Remote:   TLS on port 6466 with the same client certificate.
@MainActor
final class AndroidTVController: BaseTVController, TVController {
    let capabilities: TVCapabilities = [.text, .apps, .wakeOnLAN]

    private var remote: ATVConnection?
    private var pairing: ATVConnection?
    private var pairingInbox: [ProtoMessage] = []
    private var pairingWaiter: CheckedContinuation<ProtoMessage?, Never>?
    private var remoteReadyWaiter: CheckedContinuation<Bool, Never>?
    private var material: ClientCertificate.Material?
    private var remoteAttempt = 0
    /// Text-field state the TV reports when its on-screen keyboard opens (needed to type).
    private var imeCounter: Int?
    private var imeFieldCounter: Int?
    private var imeValue = ""
    private var pairingWaitID = 0

    // MARK: Connect

    func connect() async {
        teardown()
        setState(.connecting)

        do {
            material = try await Task.detached(priority: .userInitiated) {
                try ClientCertificate.shared.material()
            }.value
        } catch {
            setState(.failed(error.localizedDescription))
            return
        }

        // Never paired from this phone → go straight to pairing.
        guard device.isPaired else {
            await startPairing()
            return
        }
        switch await openRemote() {
        case .ready:
            setState(.connected)
        case .unreachable:
            setState(.failed("Can't reach the TV. Make sure it's on and on the same Wi-Fi."))
        case .needsPairing:
            await startPairing()
        }
    }

    func disconnect() {
        teardown()
        setState(.disconnected)
    }

    private func teardown() {
        imeCounter = nil; imeFieldCounter = nil; imeValue = ""
        remote?.onClose = nil
        remote?.close(); remote = nil
        pairing?.onClose = nil
        pairing?.close(); pairing = nil
        pairingInbox = []
        pairingWaiter?.resume(returning: nil); pairingWaiter = nil
        remoteReadyWaiter?.resume(returning: false); remoteReadyWaiter = nil
    }

    // MARK: Remote channel (6466)

    private enum RemoteResult { case ready, needsPairing, unreachable }

    private func openRemote() async -> RemoteResult {
        guard let material else { return .unreachable }
        let conn = ATVConnection()
        remote = conn
        conn.onMessage = { [weak self] msg in Task { @MainActor in self?.handleRemote(msg) } }
        conn.onClose = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.remoteReadyWaiter?.resume(returning: false); self.remoteReadyWaiter = nil
                if self.state == .connected { self.setState(.failed("Connection to the TV was lost.")) }
            }
        }
        do {
            try await conn.open(host: device.host, port: UInt16(device.port ?? 6466), identity: material.identity)
        } catch ATVConnectionError.tlsRejected {
            return .needsPairing   // the TV no longer knows our certificate
        } catch {
            return .unreachable    // TV off, wrong IP, or not an Android TV
        }

        // An unpaired client gets disconnected right after the handshake; a paired one
        // receives RemoteConfigure within a moment.
        remoteAttempt += 1
        let attempt = remoteAttempt
        let ready = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            remoteReadyWaiter = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard let self, self.remoteAttempt == attempt else { return }
                self.remoteReadyWaiter?.resume(returning: false)
                self.remoteReadyWaiter = nil
            }
        }
        if ready { return .ready }
        conn.onClose = nil
        conn.close()
        remote = nil
        return .needsPairing
    }

    private func handleRemote(_ msg: ProtoMessage) {
        // RemoteMessage field numbers (remotemessage.proto)
        if let configure = msg[1]?.message {
            let vendor = configure[2]?.message?[2]?.string
            let model = configure[2]?.message?[1]?.string
            if let model, !model.isEmpty {
                updateDevice { d in d.model = [vendor, model].compactMap { $0 }.joined(separator: " ") }
            }
            var w = ProtoWriter()
            w.field(1) { cfg in
                cfg.field(1, int: 622)
                cfg.field(2) { info in
                    info.field(1, string: "iPhone")
                    info.field(2, string: "Apple")
                    info.field(3, int: 1)
                    info.field(4, string: "1")
                    info.field(5, string: "androidtv-remote")
                    info.field(6, string: "1.0.0")
                }
            }
            sendRemote(w)
            // Only paired clients are sent RemoteConfigure, so we're in.
            remoteReadyWaiter?.resume(returning: true); remoteReadyWaiter = nil
            return
        }
        if msg.has(2) { // RemoteSetActive
            var w = ProtoWriter()
            w.field(2) { $0.field(1, int: 622) }
            sendRemote(w)
            remoteReadyWaiter?.resume(returning: true); remoteReadyWaiter = nil
            return
        }
        if let edit = msg[21]?.message { // RemoteImeBatchEdit — TV's keyboard state
            imeCounter = edit[1]?.int ?? imeCounter
            imeFieldCounter = edit[2]?.int ?? imeFieldCounter
            if let value = edit[3]?.message?[2]?.message?[3]?.string { imeValue = value }
            return
        }
        if let show = msg[22]?.message { // RemoteImeShowRequest — a text field got focus
            if let status = show[2]?.message {
                imeFieldCounter = status[1]?.int ?? imeFieldCounter
                imeValue = status[2]?.string ?? ""
            }
            return
        }
        if let ping = msg[8]?.message { // RemotePingRequest → RemotePingResponse
            var w = ProtoWriter()
            w.field(9) { $0.field(1, int: ping[1]?.int ?? 0) }
            sendRemote(w)
            return
        }
    }

    private func sendRemote(_ w: ProtoWriter) {
        guard let remote else { return }
        Task { try? await remote.send(w) }
    }

    // MARK: Pairing channel (6467)

    private func startPairing() async {
        guard let material else { return }
        let conn = ATVConnection()
        pairing = conn
        conn.onMessage = { [weak self] msg in Task { @MainActor in self?.receivePairing(msg) } }
        conn.onClose = { [weak self] _ in
            Task { @MainActor in self?.pairingWaiter?.resume(returning: nil); self?.pairingWaiter = nil }
        }
        do {
            try await conn.open(host: device.host, port: 6467, identity: material.identity)

            // 1. PairingRequest
            try await conn.send(outer { $0.field(10) { r in
                r.field(1, string: "atvremote")
                r.field(2, string: Brand.tvClientName)
            } })
            try await expect(field: 11)

            // 2. Options: we can type a 6-symbol hexadecimal code.
            try await conn.send(outer { $0.field(20) { o in
                o.field(1) { enc in enc.field(1, int: 3); enc.field(2, int: 6) }
                o.field(3, int: 1) // ROLE_TYPE_INPUT
            } })
            try await expect(field: 20)

            // 3. Configuration → TV displays the code.
            try await conn.send(outer { $0.field(30) { c in
                c.field(1) { enc in enc.field(1, int: 3); enc.field(2, int: 6) }
                c.field(2, int: 1)
            } })
            try await expect(field: 31)
            setState(.awaitingPIN)
        } catch ATVConnectionError.unreachable {
            pairing?.close(); pairing = nil
            setState(.failed("Can't reach the TV. Make sure it's on and on the same Wi-Fi."))
        } catch {
            pairing?.close(); pairing = nil
            setState(.failed("Pairing couldn't start. Make sure the TV is on and try again."))
        }
    }

    func submitPIN(_ pin: String) async {
        guard let conn = pairing, let material,
              let serverCert = conn.serverCertificate,
              let serverKey = SecCertificateCopyKey(serverCert),
              let (sn, se) = RSAKeyParts.from(publicKey: serverKey) else {
            setState(.failed("Pairing session expired. Try again."))
            return
        }
        guard let secret = AndroidTVPairingSecret.compute(
            code: pin, clientModulus: material.modulus, clientExponent: material.exponent,
            serverModulus: sn, serverExponent: se) else {
            // Keep the pairing session open so the user can retype.
            setState(.pinRejected)
            return
        }
        setState(.connecting)
        do {
            try await conn.send(outer { $0.field(40) { $0.field(1, bytes: secret) } })
            try await expect(field: 41)
        } catch {
            pairing?.close(); pairing = nil
            setState(.failed("The TV rejected the code. Try again."))
            return
        }
        pairing?.close(); pairing = nil
        updateDevice { $0.isPaired = true }

        switch await openRemote() {
        case .ready: setState(.connected)
        default: setState(.failed("Paired, but the remote channel didn't open. Try again."))
        }
    }

    private func outer(_ build: (inout ProtoWriter) -> Void) -> ProtoWriter {
        var w = ProtoWriter()
        w.field(1, int: 2)    // protocol_version
        w.field(2, int: 200)  // STATUS_OK
        build(&w)
        return w
    }

    private func receivePairing(_ msg: ProtoMessage) {
        if let waiter = pairingWaiter {
            pairingWaiter = nil
            waiter.resume(returning: msg)
        } else {
            pairingInbox.append(msg)
        }
    }

    private func nextPairingMessage(timeout: TimeInterval = 8) async -> ProtoMessage? {
        if !pairingInbox.isEmpty { return pairingInbox.removeFirst() }
        pairingWaitID += 1
        let id = pairingWaitID
        return await withCheckedContinuation { (c: CheckedContinuation<ProtoMessage?, Never>) in
            pairingWaiter = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard let self, self.pairingWaitID == id else { return }
                self.pairingWaiter?.resume(returning: nil)
                self.pairingWaiter = nil
            }
        }
    }

    private func expect(field: Int) async throws {
        guard let msg = await nextPairingMessage() else { throw TVError.timeout }
        let status = msg[2]?.int ?? 0
        if status == 402 { throw TVError.badPIN }
        guard status == 200, msg.has(field) else {
            throw TVError.protocolError("Unexpected pairing reply (status \(status)).")
        }
    }

    // MARK: Commands

    private func inject(_ keyCode: Int, direction: Int = 3) async throws {
        try requireConnected()
        guard let remote else { throw TVError.notConnected }
        var w = ProtoWriter()
        w.field(10) { k in
            k.field(1, int: keyCode)
            k.field(2, int: direction) // SHORT
        }
        try await remote.send(w)
    }

    func send(_ key: RemoteKey) async throws {
        guard let code = Self.keyCode(key) else { throw TVError.unsupported("This button") }
        try await inject(code)
    }

    func sendText(_ text: String) async throws {
        if state != .connected || remote == nil { await connect() }
        try requireConnected()
        guard let remote else { throw TVError.notConnected }

        // Preferred: write straight into the TV's text field, like Google's own remote app.
        // Works with any characters (capitals, accents, Arabic…) and in YouTube, Netflix, Play Store.
        if let ime = imeCounter, let field = imeFieldCounter {
            let newValue = imeValue + text
            let end = max(newValue.utf16.count - 1, 0)
            var w = ProtoWriter()
            w.field(21) { e in                       // RemoteImeBatchEdit
                e.field(1, int: ime)
                e.field(2, int: field)
                e.field(3) { info in                 // RemoteEditInfo
                    info.field(1, int: 1)            // insert
                    info.field(2) { obj in           // RemoteImeObject
                        obj.field(1, int: end)
                        obj.field(2, int: end)
                        obj.field(3, string: newValue)
                    }
                }
            }
            try await remote.send(w)
            imeValue = newValue
            return
        }

        // Fallback (the TV hasn't opened a text field yet): type with key presses.
        var typedAny = false
        for ch in text {
            if ch.isUppercase, ch.isASCII, let code = Self.charKeyCode(ch) {
                try await inject(59, direction: 1)   // hold SHIFT
                try await inject(code)
                try await inject(59, direction: 2)   // release SHIFT
                typedAny = true
            } else if let code = Self.charKeyCode(ch) {
                try await inject(code)
                typedAny = true
            }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        if !typedAny { throw TVError.protocolError("Open a search box on the TV first, then type again.") }
    }

    /// Google TV / Android TV can't list installed apps over this protocol, so we offer the
    /// popular ones, each opened through its own deep link.
    func fetchApps() async throws -> [TVApp] {
        AppCatalog.entries.compactMap { e in
            e.androidLaunchID.map { TVApp(id: $0, name: e.name, iconURL: e.iconURL) }
        }
    }

    func launch(_ app: TVApp) async throws {
        if state != .connected || remote == nil { await connect() }   // socket may have dropped while idle
        try requireConnected()
        guard let remote else { throw TVError.notConnected }
        // RemoteMessage.remote_app_link_launch_request (field 90) { app_link = 1 }
        var w = ProtoWriter()
        w.field(90) { $0.field(1, string: app.id) }
        try await remote.send(w)
    }

    /// android.view.KeyEvent key codes.
    static func keyCode(_ key: RemoteKey) -> Int? {
        if let d = key.digit { return 7 + d } // KEYCODE_0 = 7
        switch key {
        case .power: return 26
        case .powerOn: return 224        // KEYCODE_WAKEUP
        case .powerOff: return 223       // KEYCODE_SLEEP
        case .up: return 19
        case .down: return 20
        case .left: return 21
        case .right: return 22
        case .ok: return 23
        case .enter: return 66
        case .back, .exit: return 4
        case .home: return 3
        case .menu: return 82
        case .settings: return 176
        case .info: return 165
        case .guide: return 172
        case .search: return 84
        case .volumeUp: return 24
        case .volumeDown: return 25
        case .mute: return 164
        case .channelUp: return 166
        case .channelDown: return 167
        case .playPause: return 85
        case .play: return 126
        case .pause: return 127
        case .stop: return 86
        case .rewind: return 89
        case .fastForward: return 90
        case .next: return 87
        case .previous: return 88
        case .input: return 178
        case .backspace: return 67
        default: return nil
        }
    }

    static func charKeyCode(_ ch: Character) -> Int? {
        let s = String(ch).lowercased()
        guard let scalar = s.unicodeScalars.first, s.unicodeScalars.count == 1 else { return nil }
        switch scalar {
        case "a"..."z": return 29 + Int(scalar.value - 97)
        case "0"..."9": return 7 + Int(scalar.value - 48)
        case " ": return 62
        case ".": return 56
        case ",": return 55
        case "@": return 77
        case "-": return 69
        case "/": return 76
        case "'": return 75
        case "=": return 70
        case ";": return 74
        case "+": return 81
        case "\n": return 66
        default: return nil
        }
    }
}
