import SwiftUI

/// "● Living Room · Samsung QN90   wifi" pill showing the active TV and its state.
struct ConnectionChip: View {
    let session: RemoteSession
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                    .background(Circle().fill(dotColor.opacity(0.18)).frame(width: 15, height: 15))
                    .shadow(color: dotColor, radius: 6)
                if let d = session.device {
                    Text(d.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    Text("· " + (session.state.isConnected ? (d.model ?? d.brand.displayName) : session.state.label))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                } else {
                    Text("Choose your TV").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                }
                Spacer(minLength: 4)
                if session.state == .connecting {
                    ProgressView().tint(Theme.accent).scaleEffect(0.8)
                } else {
                    Image(systemName: session.state.isConnected ? "wifi" : "chevron.right")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(Capsule().fill(Theme.surface.opacity(0.75)))
            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(PressScaleStyle())
        .padding(.horizontal, 26)
    }

    private var dotColor: Color {
        switch session.state {
        case .connected: return Theme.success
        case .failed: return Color(hex: 0xC0614A)
        case .disconnected: return Theme.textMuted
        default: return Theme.accent
        }
    }
}

enum VelourTab: Int, CaseIterable {
    case remote, touch, library, rooms
    var icon: String {
        switch self {
        case .remote: return "av.remote"
        case .touch: return "hand.tap"
        case .library: return "square.grid.2x2"
        case .rooms: return "tv"
        }
    }
    var title: String {
        switch self {
        case .remote: return "Remote"
        case .touch: return "Touch"
        case .library: return "Library"
        case .rooms: return "Rooms"
        }
    }
}

/// Floating capsule tab bar.
struct VelourTabBar: View {
    @Binding var selection: VelourTab
    @Namespace private var ns

    var body: some View {
        HStack {
            ForEach(VelourTab.allCases, id: \.self) { tab in
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { selection = tab }
                } label: {
                    ZStack {
                        if selection == tab {
                            Circle()
                                .fill(LinearGradient(colors: [Theme.accentLight.opacity(0.18), Theme.accent.opacity(0.06)],
                                                     startPoint: .top, endPoint: .bottom))
                                .overlay(Circle().strokeBorder(Theme.accentLight.opacity(0.35), lineWidth: 1))
                                .matchedGeometryEffect(id: "tab", in: ns)
                        }
                        Image(systemName: tab.icon)
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(selection == tab ? Theme.accentLight : Theme.textMuted)
                    }
                    .frame(width: 52, height: 52)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 66)
        .background(Capsule().fill(.ultraThinMaterial).environment(\.colorScheme, .dark))
        .background(Capsule().fill(Theme.surface.opacity(0.85)))
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 20, y: 12)
        .padding(.horizontal, 22)
    }
}

/// Brief message at the top of the screen.
struct Toast: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.4), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
            .padding(.horizontal, 24)
    }
}

/// Monogram tile for apps without an icon.
struct AppTile: View {
    let app: TVApp
    var highlighted = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(highlighted ? AnyShapeStyle(Theme.accentFill) : AnyShapeStyle(Theme.metalFill))
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(highlighted ? Theme.accentHighlight.opacity(0.4) : Theme.hairline, lineWidth: 1)
                if let url = app.iconURL ?? AppCatalog.iconURL(for: app.name) {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                        if let image = phase.image {
                            image.resizable().interpolation(.high).scaledToFit()
                                .frame(width: 40, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                                .transition(.opacity)
                        } else {
                            monogram
                        }
                    }
                } else {
                    monogram
                }
            }
            .frame(height: 72)
            .shadow(color: .black.opacity(0.5), radius: 10, y: 6)
            Caption(app.name, size: 8.5, spacing: 1.6)
                .lineLimit(1)
        }
    }

    private var monogram: some View {
        Text(String(app.name.prefix(1)))
            .font(Theme.display(28, italic: true))
            .foregroundStyle(highlighted ? Theme.ink : Theme.accentLight)
    }
}

/// Slim banner shown at the top when the TV can't be reached because of the system
/// (no Wi-Fi, or Local Network permission refused) — with a one-tap fix.
struct PermissionBanner: View {
    let issue: Permissions.Issue

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: issue.icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.accent.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                Text(issue.message).font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if issue == .localNetworkDenied {
                Button("Settings") { Permissions.shared.openSettings() }
                    .font(.system(size: 12.5, weight: .heavy))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(Capsule().fill(Theme.accentFill))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.metalFill))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 16, y: 8)
        .padding(.horizontal, 18)
    }
}
