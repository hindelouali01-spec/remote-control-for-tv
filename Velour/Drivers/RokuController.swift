import Foundation

/// Roku External Control Protocol (ECP) — plain HTTP on port 8060.
/// Works with Roku players and all Roku TVs (TCL, Hisense, Sharp, Philips, Onn…).
/// If commands are refused, on the Roku go to Settings › System › Advanced system settings ›
/// Control by mobile apps › Network access and choose "Default" or "Permissive".
@MainActor
final class RokuController: BaseTVController, TVController {
    let capabilities: TVCapabilities = [.text, .apps, .inputs, .powerOnCommand, .wakeOnLAN]

    private var base: URL { URL(string: "http://\(device.host):\(device.port ?? 8060)")! }
    private var isTV = true

    func connect() async {
        setState(.connecting)
        do {
            let (data, status) = try await LocalHTTP.request(base.appendingPathComponent("query/device-info"))
            guard status == 200 else {
                setState(.failed(status == 403
                    ? "Roku blocked the request. Enable Settings › System › Advanced › Control by mobile apps."
                    : "This doesn't look like a Roku (HTTP \(status))."))
                return
            }
            let info = SimpleXML.flatValues(data)
            isTV = info["is-tv"] == "true"
            updateDevice { d in
                if let name = info["user-device-name"] ?? info["friendly-device-name"], !name.isEmpty, d.name.isEmpty || d.name == "Roku" {
                    d.name = name
                }
                d.model = info["model-name"] ?? d.model
                d.macAddress = info["wifi-mac"] ?? info["ethernet-mac"] ?? d.macAddress
            }
            setState(.connected)
        } catch {
            setState(.failed("Can't reach the Roku. Make sure it's on and on the same Wi-Fi."))
        }
    }

    func disconnect() { setState(.disconnected) }

    func send(_ key: RemoteKey) async throws {
        guard let name = Self.keyName(key, isTV: isTV) else { throw TVError.unsupported("This button") }
        try await keypress(name)
    }

    private func keypress(_ name: String) async throws {
        let url = base.appendingPathComponent("keypress").appendingPathComponent(name)
        let (_, status) = try await LocalHTTP.request(url, method: "POST")
        if status == 403 { throw TVError.network("Roku refused the command. Enable “Control by mobile apps” on the Roku.") }
        if status >= 400 { throw TVError.protocolError("Roku returned \(status)") }
    }

    func sendText(_ text: String) async throws {
        for scalar in text.unicodeScalars {
            let encoded = String(scalar).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            // Build the path manually so the % encoding isn't double-escaped.
            let url = URL(string: "\(base.absoluteString)/keypress/Lit_\(encoded)")!
            try await LocalHTTP.request(url, method: "POST")
        }
    }

    func fetchApps() async throws -> [TVApp] {
        let (data, _) = try await LocalHTTP.request(base.appendingPathComponent("query/apps"))
        return SimpleXML.elements(named: "app", in: data).compactMap { el in
            guard let id = el.attributes["id"] else { return nil }
            if el.attributes["type"] == "tvin" { return nil } // inputs are listed separately
            return TVApp(id: id, name: el.text,
                         iconURL: base.appendingPathComponent("query/icon/\(id)"))
        }
    }

    func launch(_ app: TVApp) async throws {
        try await LocalHTTP.request(base.appendingPathComponent("launch/\(app.id)"), method: "POST")
    }

    func fetchInputs() async throws -> [TVInputSource] {
        guard isTV else { return [] }
        let (data, _) = try await LocalHTTP.request(base.appendingPathComponent("query/apps"))
        var inputs = SimpleXML.elements(named: "app", in: data)
            .filter { $0.attributes["type"] == "tvin" }
            .compactMap { el -> TVInputSource? in
                guard let id = el.attributes["id"] else { return nil }
                return TVInputSource(id: id, name: el.text)
            }
        if inputs.isEmpty {
            inputs = (1...4).map { TVInputSource(id: "InputHDMI\($0)", name: "HDMI \($0)") }
        }
        return inputs
    }

    func switchInput(_ input: TVInputSource) async throws {
        if input.id.hasPrefix("Input") {
            try await keypress(input.id)
        } else {
            try await LocalHTTP.request(base.appendingPathComponent("launch/\(input.id)"), method: "POST")
        }
    }

    static func keyName(_ key: RemoteKey, isTV: Bool) -> String? {
        if let d = key.digit { return "Lit_\(d)" }
        switch key {
        case .power: return isTV ? "Power" : "PowerOn"
        case .powerOn: return "PowerOn"
        case .powerOff: return "PowerOff"
        case .up: return "Up"
        case .down: return "Down"
        case .left: return "Left"
        case .right: return "Right"
        case .ok: return "Select"
        case .back, .exit: return "Back"
        case .home: return "Home"
        case .menu, .settings, .info: return "Info"
        case .guide: return "Info"
        case .search: return "Search"
        case .volumeUp: return "VolumeUp"
        case .volumeDown: return "VolumeDown"
        case .mute: return "VolumeMute"
        case .channelUp: return "ChannelUp"
        case .channelDown: return "ChannelDown"
        case .playPause, .play, .pause: return "Play"
        case .stop: return "Back"
        case .rewind, .previous: return "Rev"
        case .fastForward, .next: return "Fwd"
        case .input: return "InputHDMI1"
        case .enter: return "Enter"
        case .backspace: return "Backspace"
        default: return nil
        }
    }
}

// MARK: - Minimal XML helpers (Roku answers in tiny flat XML documents)

enum SimpleXML {
    struct Element { var attributes: [String: String]; var text: String }

    /// For documents like <device-info><model-name>…</model-name>…</device-info>
    static func flatValues(_ data: Data) -> [String: String] {
        let parser = FlatParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.values
    }

    static func elements(named name: String, in data: Data) -> [Element] {
        let parser = ElementParser(name: name)
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.elements
    }

    private final class FlatParser: NSObject, XMLParserDelegate {
        var values: [String: String] = [:]
        private var current = ""
        private var buffer = ""
        func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            current = e; buffer = ""
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { buffer += string }
        func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            let t = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, values[e] == nil { values[e] = t }
            buffer = ""
        }
    }

    private final class ElementParser: NSObject, XMLParserDelegate {
        let name: String
        var elements: [Element] = []
        private var inside: Element?
        init(name: String) { self.name = name }
        func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if e == name { inside = Element(attributes: attributes, text: "") }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { inside?.text += string }
        func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            if e == name, var el = inside {
                el.text = el.text.trimmingCharacters(in: .whitespacesAndNewlines)
                elements.append(el); inside = nil
            }
        }
    }
}
