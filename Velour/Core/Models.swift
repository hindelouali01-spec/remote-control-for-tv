import Foundation

// MARK: - Brand

enum TVBrand: String, Codable, CaseIterable, Identifiable, Sendable {
    case samsung
    case lg
    case roku
    case androidTV
    case vizio

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .samsung: return "Samsung"
        case .lg: return "LG"
        case .roku: return "Roku"
        case .androidTV: return "Smart TV"
        case .vizio: return "Vizio"
        }
    }

    var platformName: String {
        switch self {
        case .samsung: return "Tizen"
        case .lg: return "webOS"
        case .roku: return "Roku OS"
        case .androidTV: return "Google TV & smart TVs"
        case .vizio: return "SmartCast"
        }
    }

    /// Covers TVs from other manufacturers that run this platform.
    var alsoCovers: String {
        switch self {
        case .samsung: return "Samsung Smart TVs 2016 and newer"
        case .lg: return "LG Smart TVs with webOS"
        case .roku: return "Roku players and Roku TVs (TCL, Hisense, Sharp, Philips…)"
        case .androidTV: return "Sony, TCL, Hisense, Philips, Xiaomi, Sharp, Nvidia Shield, Chromecast with Google TV"
        case .vizio: return "Vizio SmartCast TVs"
        }
    }

    /// How the user authorises the first connection.
    var pairingStyle: PairingStyle {
        switch self {
        case .samsung, .lg: return .acceptOnTV
        case .roku: return .none
        case .androidTV, .vizio: return .pinCode
        }
    }
}

enum PairingStyle: Sendable {
    case none
    case acceptOnTV
    case pinCode
}

// MARK: - Device

struct TVDevice: Codable, Identifiable, Hashable, Sendable {
    var brand: TVBrand
    var host: String
    var name: String
    var model: String?
    var macAddress: String?
    /// Brand-specific port override (e.g. Vizio 7345 vs 9000, LG 3001 vs 3000).
    var port: Int?
    var lastConnected: Date?
    var isPaired: Bool = false

    var id: String { "\(brand.rawValue)@\(host)" }

    var subtitle: String {
        if let model, !model.isEmpty { return "\(brand.displayName) · \(model)" }
        return "\(brand.displayName) · \(brand.platformName)"
    }
}

// MARK: - Apps & inputs

struct TVApp: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var name: String
    var iconURL: URL?
}

struct TVInputSource: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
}

// MARK: - Keys

enum RemoteKey: String, CaseIterable, Sendable {
    case power, powerOn, powerOff
    case up, down, left, right, ok
    case back, home, menu, exit, info, settings, guide, search
    case volumeUp, volumeDown, mute
    case channelUp, channelDown
    case playPause, play, pause, stop, rewind, fastForward, next, previous
    case input
    case num0, num1, num2, num3, num4, num5, num6, num7, num8, num9
    case enter, backspace

    static func number(_ n: Int) -> RemoteKey {
        [.num0, .num1, .num2, .num3, .num4, .num5, .num6, .num7, .num8, .num9][max(0, min(9, n))]
    }

    var digit: Int? {
        switch self {
        case .num0: return 0
        case .num1: return 1
        case .num2: return 2
        case .num3: return 3
        case .num4: return 4
        case .num5: return 5
        case .num6: return 6
        case .num7: return 7
        case .num8: return 8
        case .num9: return 9
        default: return nil
        }
    }
}

// MARK: - Connection state

enum ConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    /// Samsung / LG: the user must press "Allow" on the TV.
    case awaitingApprovalOnTV
    /// Android TV / Vizio: the TV shows a code the user must type in.
    case awaitingPIN
    /// The code was wrong; the TV is still waiting for the right one.
    case pinRejected
    case connected
    case failed(String)

    var isConnected: Bool { self == .connected }
    var needsPIN: Bool { self == .awaitingPIN || self == .pinRejected }

    var label: String {
        switch self {
        case .disconnected: return "Not connected"
        case .connecting: return "Connecting…"
        case .awaitingApprovalOnTV: return "Accept the request on your TV"
        case .awaitingPIN: return "Enter the code shown on your TV"
        case .pinRejected: return "That code didn't match — check the TV and try again"
        case .connected: return "Connected"
        case .failed(let msg): return msg
        }
    }
}

struct TVCapabilities: OptionSet, Sendable {
    let rawValue: Int
    static let text = TVCapabilities(rawValue: 1 << 0)
    static let apps = TVCapabilities(rawValue: 1 << 1)
    static let inputs = TVCapabilities(rawValue: 1 << 2)
    static let pointer = TVCapabilities(rawValue: 1 << 3)
    static let wakeOnLAN = TVCapabilities(rawValue: 1 << 4)
    static let powerOnCommand = TVCapabilities(rawValue: 1 << 5)
}

// MARK: - Errors

enum TVError: LocalizedError {
    case notConnected
    case unsupported(String)
    case timeout
    case pairingRejected
    case badPIN
    case protocolError(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "The TV is not connected."
        case .unsupported(let what): return "\(what) isn't supported on this TV."
        case .timeout: return "The TV didn't respond in time."
        case .pairingRejected: return "The TV rejected the connection. Try again and press Allow on the TV."
        case .badPIN: return "That code didn't match. Try again."
        case .protocolError(let m): return m
        case .network(let m): return m
        }
    }
}
