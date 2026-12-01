import SwiftUI

@main
struct VelourApp: App {
    @State private var store: DeviceStore
    @State private var session: RemoteSession
    @State private var discovery = DiscoveryService()

    init() {
        let store = DeviceStore()
        _store = State(initialValue: store)
        _session = State(initialValue: RemoteSession(store: store))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(session)
                .environment(discovery)
        }
    }
}
