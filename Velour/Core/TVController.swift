import Foundation

/// Every brand driver implements this. All methods are called from the main actor;
/// drivers do their own networking off the main thread.
@MainActor
protocol TVController: AnyObject {
    var device: TVDevice { get }
    var capabilities: TVCapabilities { get }
    var state: ConnectionState { get }
    /// Called whenever `state` changes. Set by `RemoteSession`.
    var onStateChange: ((ConnectionState) -> Void)? { get set }
    /// Called when the driver learns more about the device (model, MAC…).
    var onDeviceUpdate: ((TVDevice) -> Void)? { get set }

    func connect() async
    func disconnect()
    func submitPIN(_ pin: String) async

    func send(_ key: RemoteKey) async throws
    func sendText(_ text: String) async throws
    func fetchApps() async throws -> [TVApp]
    func launch(_ app: TVApp) async throws
    func fetchInputs() async throws -> [TVInputSource]
    func switchInput(_ input: TVInputSource) async throws

    // Pointer (LG only, others fall back to arrows).
    func movePointer(dx: Double, dy: Double) async throws
    func pointerClick() async throws
    func scroll(dy: Double) async throws
}

extension TVController {
    func submitPIN(_ pin: String) async {}
    func sendText(_ text: String) async throws { throw TVError.unsupported("Typing") }
    func fetchApps() async throws -> [TVApp] { [] }
    func launch(_ app: TVApp) async throws { throw TVError.unsupported("Launching apps") }
    func fetchInputs() async throws -> [TVInputSource] { [] }
    func switchInput(_ input: TVInputSource) async throws { try await send(.input) }
    func movePointer(dx: Double, dy: Double) async throws { throw TVError.unsupported("Pointer") }
    func pointerClick() async throws { try await send(.ok) }
    func scroll(dy: Double) async throws { try await send(dy > 0 ? .down : .up) }
}

/// Base class that handles state plumbing so drivers stay focused on protocol code.
@MainActor
class BaseTVController {
    private(set) var device: TVDevice
    var onStateChange: ((ConnectionState) -> Void)?
    var onDeviceUpdate: ((TVDevice) -> Void)?

    private(set) var state: ConnectionState = .disconnected {
        didSet { if oldValue != state { onStateChange?(state) } }
    }

    init(device: TVDevice) {
        self.device = device
    }

    func setState(_ s: ConnectionState) { state = s }

    func updateDevice(_ change: (inout TVDevice) -> Void) {
        change(&device)
        onDeviceUpdate?(device)
    }

    func requireConnected() throws {
        guard state == .connected else { throw TVError.notConnected }
    }
}

enum TVControllerFactory {
    @MainActor
    static func make(for device: TVDevice) -> TVController {
        switch device.brand {
        case .roku: return RokuController(device: device)
        case .samsung: return SamsungController(device: device)
        case .lg: return LGController(device: device)
        case .androidTV: return AndroidTVController(device: device)
        case .vizio: return VizioController(device: device)
        }
    }
}
