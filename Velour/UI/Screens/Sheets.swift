import SwiftUI
import StoreKit

/// Shown over everything while the TV asks for approval or a code.
struct PairingOverlay: View {
    @Environment(RemoteSession.self) private var session
    @State private var code = ""
    @FocusState private var focused: Bool

    private var isPIN: Bool { session.state.needsPIN }
    private var brand: TVBrand? { session.device?.brand }
    private var codeLength: Int { brand == .vizio ? 4 : 6 }

    var body: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
                .onTapGesture { if !isPIN { session.disconnect() } }

            VStack(spacing: 22) {
                ZStack {
                    Circle().stroke(Theme.accent.opacity(0.25), lineWidth: 1).frame(width: 120, height: 120)
                    Circle().stroke(Theme.accent.opacity(0.4), lineWidth: 1).frame(width: 90, height: 90)
                    Circle().fill(Theme.accentFill).frame(width: 60, height: 60)
                        .overlay(Image(systemName: isPIN ? "number" : "hand.tap").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink))
                        .shadow(color: Theme.accent.opacity(0.5), radius: 20)
                }

                VStack(spacing: 8) {
                    Text(isPIN ? "Enter the code" : "Look at your TV")
                        .font(Theme.display(28, italic: true)).foregroundStyle(Theme.text)
                    Text(instructions)
                        .font(.system(size: 13.5)).foregroundStyle(Theme.textMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isPIN {
                    TextField("", text: $code)
                        .focused($focused)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .keyboardType(brand == .vizio ? .numberPad : .asciiCapable)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 30, weight: .medium, design: .monospaced))
                        .tracking(10)
                        .foregroundStyle(Theme.accentLight)
                        .frame(height: 64)
                        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.surfaceDeep))
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(session.state == .pinRejected ? Color(hex: 0xC0614A) : Theme.hairline))
                        .onChange(of: code) { _, new in
                            let filtered = String(new.uppercased().filter { $0.isHexDigit }.prefix(codeLength))
                            if filtered != new { code = filtered }
                        }
                        .onAppear { focused = true }

                    GoldCapsuleButton(title: "Pair", busy: session.state == .connecting) {
                        Task { await session.submitPIN(code) }
                    }
                    .disabled(code.count != codeLength)
                    .opacity(code.count == codeLength ? 1 : 0.5)
                } else {
                    ProgressView().tint(Theme.accent).scaleEffect(1.2)
                }

                Button("Cancel") { session.disconnect() }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(28)
            .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Theme.background))
            .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(Theme.accent.opacity(0.3)))
            .shadow(color: .black.opacity(0.8), radius: 40)
            .padding(.horizontal, 22)
        }
        .onChange(of: session.state) { _, s in if s == .pinRejected { code = "" } }
    }

    private var instructions: String {
        if session.state == .pinRejected { return "That code didn't match. Check the TV and type it again." }
        switch brand {
        case .samsung: return "Your Samsung TV is asking to allow “\(Brand.tvClientName)”. Select Allow with the TV remote."
        case .lg: return "Your LG TV is asking to accept a new device. Select Accept with the TV remote."
        case .androidTV: return "Type the 6-character code now shown on your TV."
        case .vizio: return "Type the 4-digit PIN now shown on your TV."
        default: return "Follow the prompt on your TV."
        }
    }
}

struct KeyboardSheet: View {
    @Environment(RemoteSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            VelourBackground()
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Type on TV").font(Theme.display(30, italic: true)).foregroundStyle(Theme.text)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").foregroundStyle(Theme.textMuted).padding(10)
                    }
                }
                Text("Open a search box on the TV first, then type here.")
                    .font(.system(size: 13)).foregroundStyle(Theme.textMuted)

                TextField("", text: $text, prompt: Text("Search or type…").foregroundStyle(Theme.textMuted))
                    .focused($focused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.send)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 18).frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.hairline))
                    .onSubmit(send)

                HStack(spacing: 12) {
                    VelourButton(shape: AnyShape(Capsule()), repeats: true, accessibility: "Delete", action: { session.press(.backspace) }) {
                        Image(systemName: "delete.left").font(.system(size: 17))
                    }.frame(height: 52)
                    VelourButton(shape: AnyShape(Capsule()), accessibility: "Enter", action: { session.press(.enter) }) {
                        Image(systemName: "return").font(.system(size: 17))
                    }.frame(height: 52)
                    VelourButton(finish: .accent, shape: AnyShape(Capsule()), accessibility: "Send", action: send) {
                        Text("SEND").font(.system(size: 13, weight: .semibold)).tracking(3)
                    }.frame(height: 52)
                }
                Spacer()
            }
            .padding(26)
        }
        .presentationDetents([.medium])
        .presentationBackground(Theme.background)
        .onAppear { focused = true }
    }

    private func send() {
        guard !text.isEmpty else { return }
        session.type(text)
        text = ""
    }
}

struct SettingsView: View {
    @Environment(RemoteSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var confirmReset = false

    var body: some View {
        ZStack {
            VelourBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Text("Settings").font(Theme.display(32, italic: true)).foregroundStyle(Theme.text)
                        Spacer()
                        Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(Theme.textMuted).padding(10) }
                    }

                    SectionHeader(title: "Colour")
                    ThemePicker(cardHeight: 230)
                        .padding(.horizontal, -26)
                        .padding(.vertical, 4)

                    if let d = session.device {
                        SectionHeader(title: "This TV")
                        Card {
                            VStack(alignment: .leading, spacing: 10) {
                                row("Name", d.name)
                                row("Brand", d.brand.displayName)
                                row("Model", d.model ?? "—")
                                row("Address", d.host)
                                row("Power on over Wi-Fi", d.macAddress == nil ? "Not available" : "Ready")
                            }
                            .padding(18)
                        }
                    }

                    SectionHeader(title: "Permissions")
                    LinkGroup {
                        permissionRow("wifi", "Wi-Fi",
                                      Permissions.shared.isOnWiFi ? "Connected" : "Not connected",
                                      ok: Permissions.shared.isOnWiFi, action: nil)
                        divider
                        permissionRow("network", "Local Network", localNetworkLabel,
                                      ok: Permissions.shared.localNetwork != .denied,
                                      action: Permissions.shared.localNetwork == .denied ? { Permissions.shared.openSettings() } : nil)
                    }

                    SectionHeader(title: "If something doesn't work")
                    Card {
                        VStack(alignment: .leading, spacing: 14) {
                            tip("Same Wi-Fi", "Your iPhone and TV must be on the same network (not a guest network).")
                            tip("Local Network", "Allow \(Brand.shortName) in iPhone Settings › Privacy & Security › Local Network.")
                            tip("Roku", "Settings › System › Advanced system settings › Control by mobile apps › Network access: Default.")
                            tip("Samsung", "Settings › General › External Device Manager › Device Connection Manager › Access Notification: First Time Only.")
                            tip("LG", "Settings › Connection › Mobile TV On / LG Connect Apps: On.")
                            tip("Turn on from the app", "Samsung: Power On with Mobile. LG: Turn on via Wi-Fi. Other smart TVs: Network standby.")
                        }
                        .padding(18)
                    }

                    SectionHeader(title: "Advanced")
                    Button { confirmReset = true } label: {
                        Card {
                            HStack {
                                Text("Reset smart TV pairing").foregroundStyle(Theme.text)
                                Spacer()
                                Image(systemName: "arrow.counterclockwise").foregroundStyle(Theme.accent)
                            }
                            .padding(18)
                        }
                    }
                    .confirmationDialog("Reset smart TV pairing?", isPresented: $confirmReset, titleVisibility: .visible) {
                        Button("Reset", role: .destructive) { ClientCertificate.shared.reset() }
                    } message: {
                        Text("You'll need to type a new code on each Google TV and smart TV that pairs with a code.")
                    }

                    SectionHeader(title: "Help")
                    LinkGroup {
                        linkRow("questionmark.circle", "Help & Support") { openURL(Brand.supportURL) }
                        divider
                        linkRow("envelope", "Contact Us") { openURL(Brand.contactURL(device: session.device)) }
                    }

                    SectionHeader(title: "About")
                    LinkGroup {
                        linkRow("star", "Rate the App", external: false) {
                            // Write-a-review page in the App Store (always works, unlike the
                            // system prompt, which iOS may silently skip).
                            openURL(Brand.writeReviewURL)
                        }
                        divider
                        ShareLink(item: Brand.appStoreURL,
                                  subject: Text(Brand.appName),
                                  message: Text("Control any smart TV from your iPhone with \(Brand.appName).")) {
                            rowLabel("square.and.arrow.up", "Share the App", external: false)
                        }
                        .buttonStyle(.plain)
                        divider
                        linkRow("globe", "Website") { openURL(Brand.websiteURL) }
                    }

                    SectionHeader(title: "Legal")
                    LinkGroup {
                        linkRow("hand.raised", "Privacy Policy") { openURL(Brand.privacyURL) }
                        divider
                        linkRow("doc.text", "Terms of Use") { openURL(Brand.termsURL) }
                    }

                    Text("\(Brand.appName)\nVersion \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                        .font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 10)
                }
                .padding(26)
            }
        }
        .presentationBackground(Theme.background)
    }

    // MARK: Permission rows

    private var localNetworkLabel: String {
        switch Permissions.shared.localNetwork {
        case .allowed: return "Allowed"
        case .denied: return "Off — tap to fix"
        case .unknown: return Permissions.shared.isOnWiFi ? "Checking…" : "Needs Wi-Fi"
        }
    }

    @ViewBuilder
    private func permissionRow(_ icon: String, _ title: String, _ value: String, ok: Bool,
                               action: (() -> Void)?) -> some View {
        let content = HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ok ? Theme.accent : Color(hex: 0xFF6166))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill((ok ? Theme.accent : Color(hex: 0xFF6166)).opacity(0.12)))
            Text(title).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer()
            Text(value).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ok ? Theme.textMuted : Color(hex: 0xFF6166))
            if action != nil {
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.textMuted)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
        .contentShape(Rectangle())

        if let action {
            Button(action: action) { content }.buttonStyle(RowPressStyle())
        } else {
            content
        }
    }

    // MARK: Link rows

    private var divider: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 58)
    }

    private func rowLabel(_ icon: String, _ title: String, external: Bool = true) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.opacity(0.12)))
            Text(title).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer()
            Image(systemName: external ? "arrow.up.right" : "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.textMuted)
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
        .contentShape(Rectangle())
    }

    private func linkRow(_ icon: String, _ title: String, external: Bool = true,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) { rowLabel(icon, title, external: external) }
            .buttonStyle(RowPressStyle())
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
            Spacer()
            Text(v).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
        }
    }

    private func tip(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.accentLight)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.textMuted)
        }
    }
}

/// Rounded group that holds a list of settings rows.
private struct LinkGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.metalFill))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.metalStroke, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.06 : 0))
    }
}
