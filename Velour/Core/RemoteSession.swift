import Foundation
import Observation
import UIKit

/// The single source of truth the UI talks to. Owns the active brand driver.
@Observable
@MainActor
final class RemoteSession {
    let store: DeviceStore

    private(set) var controller: TVController?
    private(set) var state: ConnectionState = .disconnected
    private(set) var apps: [TVApp] = []
    private(set) var inputs: [TVInputSource] = []
    var lastError: String?
    /// Short confirmation shown as a toast (e.g. "Opening Netflix on your TV").
    var notice: String?

    var device: TVDevice? { controller?.device }
    var capabilities: TVCapabilities { controller?.capabilities ?? [] }

    private let impact = UIImpactFeedbackGenerator(style: .soft)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .rigid)
    private var reconnectTask: Task<Void, Never>?

    init(store: DeviceStore) {
        self.store = store
    }

    // MARK: Connection

    func connect(to device: TVDevice) async {
        reconnectTask?.cancel()
        controller?.onStateChange = nil
        controller?.disconnect()
        apps = []; inputs = []; lastError = nil

        let c = TVControllerFactory.make(for: device)
        c.onStateChange = { [weak self] s in self?.handleState(s) }
        c.onDeviceUpdate = { [weak self] d in self?.store.upsert(d) }
        controller = c
        store.upsert(device)
        store.lastUsedID = device.id
        await c.connect()
    }

    func reconnect() async {
        guard let d = controller?.device ?? store.lastUsed else { return }
        await connect(to: d)
    }

    func disconnect() {
        reconnectTask?.cancel()
        controller?.onStateChange = nil
        controller?.disconnect()
        controller = nil
        state = .disconnected
    }

    func submitPIN(_ pin: String) async {
        await controller?.submitPIN(pin)
    }

    private func handleState(_ s: ConnectionState) {
        state = s
        if s == .connected, var d = controller?.device {
            d.isPaired = true
            d.lastConnected = Date()
            store.upsert(d)
            Task { await refreshLibrary() }
        }
        // Auto-reconnect once if a working connection drops (TV went to standby, Wi-Fi blip…).
        if case .failed = s, controller?.device.isPaired == true {
            reconnectTask?.cancel()
            reconnectTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled, let self, case .failed = self.state else { return }
                await self.controller?.connect()
            }
        }
    }

    func refreshLibrary() async {
        guard let c = controller, state == .connected else { return }
        if c.capabilities.contains(.apps) { apps = (try? await c.fetchApps()) ?? [] }
        if c.capabilities.contains(.inputs) { inputs = (try? await c.fetchInputs()) ?? [] }
    }

    // MARK: Commands

    func press(_ key: RemoteKey) {
        (key == .power || key == .ok ? heavyImpact : impact).impactOccurred()
        // Power when disconnected → try Wake-on-LAN / power-on command.
        if key == .power, state != .connected {
            Task { await powerOn() }
            return
        }
        perform { try await $0.send(key) }
    }

    func powerOn() async {
        guard let d = controller?.device ?? store.lastUsed else { return }
        if let mac = d.macAddress { _ = WakeOnLAN.send(mac: mac) }
        if controller == nil || controller?.device.id != d.id {
            await connect(to: d)
        } else {
            await controller?.connect()
        }
        // Roku & Vizio can power on via their own API while in standby.
        if state == .connected, let c = controller, c.capabilities.contains(.powerOnCommand) {
            try? await c.send(.powerOn)
        }
    }

    func type(_ text: String) {
        perform { try await $0.sendText(text) }
    }

    func launch(_ app: TVApp) {
        heavyImpact.impactOccurred()
        guard let c = controller else { lastError = "Choose a TV first."; return }
        Task {
            do {
                try await c.launch(app)
                notice = "Opening \(app.name) on your TV"
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    func switchInput(_ input: TVInputSource) {
        heavyImpact.impactOccurred()
        perform { try await $0.switchInput(input) }
    }

    func movePointer(dx: Double, dy: Double) {
        perform(haptic: false) { try await $0.movePointer(dx: dx, dy: dy) }
    }

    func pointerClick() {
        heavyImpact.impactOccurred()
        perform { try await $0.pointerClick() }
    }

    func scroll(dy: Double) {
        perform(haptic: false) { try await $0.scroll(dy: dy) }
    }

    private func perform(haptic: Bool = true, _ action: @escaping (TVController) async throws -> Void) {
        guard let c = controller else {
            lastError = "Choose a TV first."
            return
        }
        Task {
            do {
                try await action(c)
            } catch {
                lastError = error.localizedDescription
                if let e = error as? TVError, case .notConnected = e { await c.connect() }
            }
        }
    }
}
