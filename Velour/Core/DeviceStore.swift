import Foundation
import Observation

/// Persists the TVs the user has added.
@Observable
@MainActor
final class DeviceStore {
    private(set) var devices: [TVDevice] = []
    var lastUsedID: String? {
        didSet { UserDefaults.standard.set(lastUsedID, forKey: Self.lastKey) }
    }

    private static let devicesKey = "velour.devices.v1"
    private static let lastKey = "velour.lastDevice.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.devicesKey),
           let decoded = try? JSONDecoder().decode([TVDevice].self, from: data) {
            devices = decoded
        }
        lastUsedID = UserDefaults.standard.string(forKey: Self.lastKey)
    }

    var lastUsed: TVDevice? {
        devices.first { $0.id == lastUsedID } ?? devices.first
    }

    func upsert(_ device: TVDevice) {
        if let i = devices.firstIndex(where: { $0.id == device.id }) {
            var merged = device
            // Never lose information we learnt earlier.
            if merged.macAddress == nil { merged.macAddress = devices[i].macAddress }
            if merged.model == nil { merged.model = devices[i].model }
            if merged.port == nil { merged.port = devices[i].port }
            merged.isPaired = merged.isPaired || devices[i].isPaired
            devices[i] = merged
        } else {
            devices.append(device)
        }
        save()
    }

    func remove(_ device: TVDevice) {
        devices.removeAll { $0.id == device.id }
        for suffix in ["token", "clientKey", "authToken"] {
            Keychain.set(nil, for: "\(device.id).\(suffix)")
        }
        if lastUsedID == device.id { lastUsedID = devices.first?.id }
        save()
    }

    func rename(_ device: TVDevice, to name: String) {
        guard var d = devices.first(where: { $0.id == device.id }) else { return }
        d.name = name
        upsert(d)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(devices) {
            UserDefaults.standard.set(data, forKey: Self.devicesKey)
        }
    }
}
