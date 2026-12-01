import SwiftUI

struct RootView: View {
    @Environment(RemoteSession.self) private var session
    @Environment(DeviceStore.self) private var store
    @AppStorage("velour.onboarded") private var onboarded = false

    private enum Phase { case splash, onboarding, main }
    @State private var phase: Phase = .splash

    var body: some View {
        ZStack {
            VelourBackground()
            switch phase {
            case .splash:
                LaunchSplash {
                    guard onboarded else {
                        withAnimation(.easeInOut(duration: 0.5)) { phase = .onboarding }
                        return
                    }
                    withAnimation(.easeInOut(duration: 0.5)) { phase = .main }
                }
                .transition(.opacity)
            case .onboarding:
                OnboardingView {
                    onboarded = true
                    withAnimation(.easeInOut(duration: 0.5)) { phase = .main }
                }
                .transition(.opacity.combined(with: .scale(scale: 1.02)))
            case .main:
                MainView()
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            _ = Permissions.shared          // start watching Wi-Fi & Local Network
            // Start reconnecting to the last TV while the splash is still counting.
            if onboarded, session.controller == nil, let last = store.lastUsed {
                await session.connect(to: last)
            }
        }
    }
}

struct MainView: View {
    @Environment(RemoteSession.self) private var session
    @Environment(DeviceStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var tab: VelourTab = .remote
    @State private var toast: String?
    @State private var wasInBackground = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .remote: RemoteView(tab: $tab)
                case .touch: TouchView(tab: $tab)
                case .library: LibraryView(tab: $tab)
                case .rooms: RoomsView(tab: $tab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            // Content scrolling under the clock fades into black instead of colliding with it.
            VStack {
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55),
                                       .init(color: .black.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 64)
                    .ignoresSafeArea(edges: .top)
                Spacer()
            }
            .allowsHitTesting(false)

            VStack(spacing: 10) {
                VelourTabBar(selection: $tab)
            }
            .padding(.bottom, 4)
            .animation(.easeInOut(duration: 0.25), value: tab)

            if session.state == .awaitingApprovalOnTV || session.state.needsPIN {
                PairingOverlay()
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(10)
            }

            if let issue = Permissions.shared.blockingIssue {
                VStack { PermissionBanner(issue: issue).padding(.top, 4); Spacer() }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(15)
            }

            if let toast {
                VStack { Toast(text: toast).padding(.top, 8); Spacer() }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(20)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: session.state)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: Permissions.shared.blockingIssue)
        .onAppear { if store.devices.isEmpty { tab = .rooms } }
        .onChange(of: session.notice) { _, note in
            guard let note else { return }
            withAnimation { toast = note }
            session.notice = nil
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                withAnimation { if toast == note { toast = nil } }
            }
        }
        .onChange(of: session.lastError) { _, err in
            guard let err else { return }
            withAnimation { toast = err }
            session.lastError = nil
            Task {
                try? await Task.sleep(nanoseconds: 2_800_000_000)
                withAnimation { toast = nil }
            }
        }
        .onChange(of: phase) { _, p in
            if p == .background { wasInBackground = true }
            if p == .active, wasInBackground {
                wasInBackground = false
                Permissions.shared.refresh()   // back from Settings?
            }
            // Sockets die in the background; reconnect quietly when we come back.
            if p == .active, session.device != nil, !session.state.isConnected,
               session.state != .connecting, !session.state.needsPIN, session.state != .awaitingApprovalOnTV {
                Task { await session.reconnect() }
            }
        }
    }
}
