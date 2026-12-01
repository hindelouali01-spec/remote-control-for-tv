import Foundation
import Network
import UIKit
import Observation

/// Watches everything the app needs from the system to reach a TV:
///  • Wi-Fi — iOS has no Wi-Fi *permission*, but the TV is only reachable on the local network.
///  • Local Network permission — required for discovery and control. iOS offers no API to read
///    it, so we detect a refusal the way Apple suggests: a Bonjour browse fails with
///    "policy denied" (DNS-SD error -65570).
@Observable
@MainActor
final class Permissions {
    static let shared = Permissions()

    enum LocalNetworkStatus { case unknown, allowed, denied }

    private(set) var isOnWiFi = true
    private(set) var localNetwork: LocalNetworkStatus = .unknown

    /// Something the user must fix before TVs can be reached.
    var blockingIssue: Issue? {
        if !isOnWiFi { return .noWiFi }
        if localNetwork == .denied { return .localNetworkDenied }
        return nil
    }

    enum Issue {
        case noWiFi, localNetworkDenied

        var title: String {
            switch self {
            case .noWiFi: return "Connect to Wi-Fi"
            case .localNetworkDenied: return "Local Network access is off"
            }
        }
        var message: String {
            switch self {
            case .noWiFi: return "Your iPhone must be on the same Wi-Fi as your TV."
            case .localNetworkDenied: return "Turn on Local Network for TV Remote so it can find and control your TV."
            }
        }
        var icon: String {
            switch self {
            case .noWiFi: return "wifi.slash"
            case .localNetworkDenied: return "network.slash"
            }
        }
    }

    private let monitor = NWPathMonitor()
    private var browser: NWBrowser?
    private var checkTask: Task<Void, Never>?

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied &&
                (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
            Task { @MainActor in
                guard let self else { return }
                let changed = self.isOnWiFi != wifi
                self.isOnWiFi = wifi
                if wifi && (changed || self.localNetwork == .unknown) { self.checkLocalNetwork() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "permissions.path"))
    }

    /// Re-read everything (call when the app becomes active — the user may be back from Settings).
    func refresh() {
        if isOnWiFi { checkLocalNetwork() }
    }

    /// Opens this app's page in the iPhone Settings app.
    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    // MARK: Local Network detection

    private func checkLocalNetwork() {
        browser?.cancel()
        checkTask?.cancel()

        let params = NWParameters()
        params.includePeerToPeer = false
        // Any type listed in NSBonjourServices works; the browse itself triggers the iOS prompt
        // the first time, and reports "policy denied" if the user said no.
        let b = NWBrowser(for: .bonjour(type: "_googlecast._tcp", domain: nil), using: params)
        b.stateUpdateHandler = { [weak self] state in
            switch state {
            case .waiting(let error), .failed(let error):
                if case .dns(let code) = error, code == -65570 /* kDNSServiceErr_PolicyDenied */ {
                    Task { @MainActor in self?.localNetwork = .denied }
                }
            case .ready:
                Task { @MainActor in
                    // Ready without a denial shortly after ⇒ allowed.
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if self?.localNetwork != .denied { self?.localNetwork = .allowed }
                }
            default:
                break
            }
        }
        b.browseResultsChangedHandler = { [weak self] results, _ in
            if !results.isEmpty { Task { @MainActor in self?.localNetwork = .allowed } }
        }
        // A denial must be detectable again after the user flips the switch in Settings.
        if localNetwork == .denied { localNetwork = .unknown }
        b.start(queue: .main)
        browser = b

        checkTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.browser?.cancel()
            self?.browser = nil
        }
    }
}
