import SwiftUI

struct RoomsView: View {
    @Environment(RemoteSession.self) private var session
    @Environment(DeviceStore.self) private var store
    @Environment(DiscoveryService.self) private var discovery
    @Binding var tab: VelourTab
    @State private var showManual = false
    @State private var renaming: TVDevice?
    @State private var renameText = ""

    private var nearby: [TVDevice] {
        discovery.found.filter { f in !store.devices.contains { $0.id == f.id } }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ScreenHeader(number: 4, plain: "The", italic: "Rooms") {
                    HeaderButton(icon: "plus", label: "Add by IP address") { showManual = true }
                }

                Radar(active: discovery.isScanning)
                    .frame(width: 210, height: 210)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
                    .onTapGesture { discovery.start() }

                Text(discovery.isScanning ? "Discovering your screens…" : "Tap the dial to search again")
                    .font(Theme.display(18, italic: true))
                    .foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)

                if !store.devices.isEmpty {
                    SectionHeader(title: "Paired").padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 12)
                    VStack(spacing: 10) {
                        ForEach(store.devices) { d in
                            DeviceRow(device: d, isActive: session.device?.id == d.id, state: session.device?.id == d.id ? session.state : nil) {
                                connect(d)
                            }
                            .contextMenu {
                                Button("Rename", systemImage: "pencil") { renameText = d.name; renaming = d }
                                Button("Forget this TV", systemImage: "trash", role: .destructive) {
                                    if session.device?.id == d.id { session.disconnect() }
                                    store.remove(d)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 26)
                }

                SectionHeader(title: "Nearby").padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 12)
                if nearby.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(discovery.isScanning ? "Looking on your Wi-Fi…" : "No new TVs found")
                                .font(Theme.display(18, italic: true)).foregroundStyle(Theme.text)
                            Text("Make sure the TV is on and on the same Wi-Fi as this iPhone. You can also add it by IP address with ＋.")
                                .font(.system(size: 12.5)).foregroundStyle(Theme.textMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                    }
                    .padding(.horizontal, 26)
                } else {
                    VStack(spacing: 10) {
                        ForEach(nearby) { d in
                            DeviceRow(device: d, isActive: false, state: nil, actionTitle: "Pair") { connect(d) }
                        }
                    }
                    .padding(.horizontal, 26)
                }


                SupportedBrands().padding(.top, 28)

                Spacer(minLength: 140)   // room for the tab bar
            }
        }
        .onAppear { if !discovery.isScanning && discovery.found.isEmpty { discovery.start() } }
        .sheet(isPresented: $showManual) { ManualAddSheet { d in connect(d) } }
        .alert("Rename TV", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let r = renaming, !renameText.trimmingCharacters(in: .whitespaces).isEmpty {
                    store.rename(r, to: renameText)
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func connect(_ d: TVDevice) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            await session.connect(to: d)
            if session.state.isConnected { tab = .remote }
        }
    }
}

struct DeviceRow: View {
    let device: TVDevice
    let isActive: Bool
    let state: ConnectionState?
    var actionTitle: String?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Card(highlighted: isActive && state == .connected) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.metalFill)
                        RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.hairline)
                        Image(systemName: "tv").font(.system(size: 19)).foregroundStyle(isActive ? Theme.accentLight : Theme.textMuted)
                    }
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(device.name).font(Theme.display(19)).foregroundStyle(Theme.text).lineLimit(1)
                        Text(state.map { $0 == .connected ? device.subtitle : $0.label } ?? device.subtitle)
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textMuted).lineLimit(1)
                    }
                    Spacer()
                    if let actionTitle {
                        Caption(actionTitle, color: Theme.accent, size: 10, spacing: 2.5)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .overlay(Capsule().strokeBorder(Theme.hairline))
                    } else if state == .connecting {
                        ProgressView().tint(Theme.accent)
                    } else if isActive && state == .connected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.accentFill))
                    } else {
                        Image(systemName: "chevron.right").foregroundStyle(Theme.textMuted)
                    }
                }
                .padding(14)
            }
        }
        .buttonStyle(PressScaleStyle())
    }
}

struct Radar: View {
    let active: Bool
    @State private var angle: Double = 0

    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle().stroke(Theme.accent.opacity(0.14 + Double(i) * 0.12), lineWidth: 1)
                    .padding(CGFloat(i) * 28)
            }
            if active {
                Circle()
                    .fill(AngularGradient(colors: [Theme.accentLight.opacity(0.35), .clear, .clear, .clear],
                                          center: .center))
                    .rotationEffect(.degrees(angle))
            }
            VelourButton(finish: .accent, accessibility: "Search for TVs", action: {}) {
                Image(systemName: "wifi").font(.system(size: 22, weight: .semibold))
            }
            .frame(width: 60, height: 60)
            .allowsHitTesting(false)
        }
        .onAppear { spin() }
        .onChange(of: active) { _, _ in spin() }
    }

    private func spin() {
        guard active else { return }
        angle = 0
        withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { angle = 360 }
    }
}

struct SupportedBrands: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Works with")
            ForEach(TVBrand.allCases) { b in
                HStack(alignment: .top, spacing: 12) {
                    Circle().fill(Theme.accent).frame(width: 5, height: 5).padding(.top, 7)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.displayName).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                        Text(b.alsoCovers).font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                    }
                }
            }
        }
        .padding(.horizontal, 26)
    }
}

struct ManualAddSheet: View {
    @Environment(DiscoveryService.self) private var discovery
    @Environment(\.dismiss) private var dismiss
    let onFound: (TVDevice) -> Void

    @State private var ip = ""
    @State private var brand: TVBrand?
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        ZStack {
            VelourBackground()
            VStack(alignment: .leading, spacing: 18) {
                Text("Add a TV").font(Theme.display(30, italic: true)).foregroundStyle(Theme.text)
                Text("Find the IP address in your TV's network settings (for example 192.168.1.24).")
                    .font(.system(size: 13)).foregroundStyle(Theme.textMuted)

                TextField("", text: $ip, prompt: Text("192.168.1.24").foregroundStyle(Theme.textMuted))
                    .keyboardType(.decimalPad)
                    .font(.system(size: 20, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 18).frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.hairline))

                Caption("Brand (optional — we detect it)", spacing: 2)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TVBrand.allCases) { b in
                            Button { brand = (brand == b ? nil : b) } label: {
                                Text(b.displayName)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(brand == b ? Theme.ink : Theme.textMuted)
                                    .padding(.horizontal, 16).frame(height: 38)
                                    .background(Capsule().fill(brand == b ? AnyShapeStyle(Theme.accentLinear) : AnyShapeStyle(Theme.surface)))
                                    .overlay(Capsule().strokeBorder(Theme.hairline))
                            }
                        }
                    }
                }

                if let message {
                    Text(message).font(.system(size: 13)).foregroundStyle(Theme.accentLight)
                }
                Spacer()
                GoldCapsuleButton(title: "Connect", busy: busy) { Task { await add() } }
            }
            .padding(26)
            .padding(.top, 10)
        }
        .presentationDetents([.large])
        .presentationBackground(Theme.background)
    }

    private func add() async {
        let host = ip.trimmingCharacters(in: .whitespaces)
        guard NetworkInfo.ipv4ToUInt32(host) != nil else { message = "That isn't a valid IP address."; return }
        busy = true; defer { busy = false }
        if let d = await discovery.identify(host: host) {
            dismiss(); onFound(d)
        } else if let brand {
            // Couldn't auto-detect (some TVs only answer once paired) — trust the user's choice.
            let d = TVDevice(brand: brand, host: host, name: brand == .androidTV ? "Smart TV" : "\(brand.displayName) TV")
            dismiss(); onFound(d)
        } else {
            message = "No supported TV answered at \(host). Check the address, or pick the brand and try again."
        }
    }
}
