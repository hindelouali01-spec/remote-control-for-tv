import SwiftUI

/// First-run walkthrough. Calm and cinematic: one animated illustration per page,
/// text that eases in, a quiet page indicator and a single round "next" control
/// that unfolds into "Start" on the final page.
struct OnboardingView: View {
    @Environment(DiscoveryService.self) private var discovery
    let onFinish: () -> Void

    @State private var page = 0
    private let count = 5
    private var isLast: Bool { page == count - 1 }

    var body: some View {
        ZStack {
            VelourBackground()
            AmbientGlow(page: page)

            VStack(spacing: 0) {
                topBar

                TabView(selection: $page) {
                    OnboardPage(index: 0, current: page,
                                eyebrow: "Welcome",
                                title: "Remote Control\nfor Smart TV.",
                                text: "One remote for every TV: Samsung, LG, Roku, Google TV, Sony, TCL, Vizio and more smart TVs — all from your iPhone.") {
                        HeroArt()
                    }.tag(0)

                    OnboardPage(index: 1, current: page,
                                eyebrow: "Connect",
                                title: "Same Wi-Fi.\nNothing else.",
                                text: "Keep your iPhone on the same Wi-Fi as your TV. When iOS asks, tap Allow so we can find it.") {
                        ConnectArt()
                    }.tag(1)

                    OnboardPage(index: 2, current: page,
                                eyebrow: "Pair",
                                title: "Seconds,\nnot minutes.",
                                text: "Choose your TV, then press Allow on the screen or type the code it shows. Only once.") {
                        PairArt(active: page == 2)
                    }.tag(2)

                    OnboardPage(index: 3, current: page,
                                eyebrow: "Control",
                                title: "Touch. Type.\nLaunch.",
                                text: "Swipe to navigate, glide a real cursor, type with your keyboard and open apps instantly.") {
                        FeaturesArt()
                    }.tag(3)

                    ColourPage(active: isLast).tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                bottomBar
            }
        }
        .onChange(of: page) { _, p in
            UISelectionFeedbackGenerator().selectionChanged()
            // Moving past the Wi-Fi page → start discovery; iOS asks for Local Network access now.
            if p == 2, !discovery.isScanning, discovery.found.isEmpty { discovery.start() }
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack {
            HStack(spacing: 8) {
                Circle().fill(Theme.accent).frame(width: 6, height: 6)
                    .shadow(color: Theme.accent, radius: 4)
                (Text(Brand.wordmark + " ").foregroundStyle(Theme.text)
                    + Text(Brand.wordmarkSubtitle).foregroundStyle(Theme.textMuted))
                    .font(.system(size: 10.5, weight: .black))
                    .tracking(2.2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.45)) { page = count - 1 }
            } label: {
                Text("Skip")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Color.white.opacity(0.05)))
            }
            .opacity(isLast ? 0 : 1)
            .disabled(isLast)
        }
        .padding(.horizontal, 28)
        .padding(.top, 10)
        .animation(.easeInOut(duration: 0.3), value: isLast)
    }

    private var bottomBar: some View {
        HStack(alignment: .center) {
            // Page indicator — the current page stretches into a short accent bar.
            HStack(spacing: 7) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule()
                        .fill(i == page ? Theme.accent : Color.white.opacity(i < page ? 0.35 : 0.14))
                        .frame(width: i == page ? 24 : 6, height: 6)
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: page)
            .opacity(isLast ? 0 : 1)
            .frame(width: isLast ? 0 : nil, alignment: .leading)

            Spacer(minLength: 0)

            NextControl(progress: Double(page + 1) / Double(count), isLast: isLast, action: next)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
        .frame(height: 96)
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: isLast)
    }

    private func next() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        if !isLast {
            withAnimation(.easeInOut(duration: 0.45)) { page += 1 }
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onFinish()
        }
    }
}

/// Round arrow with a progress ring; on the last page it unfolds into a wide "Start".
private struct NextControl: View {
    let progress: Double
    let isLast: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Capsule().fill(Theme.accentFill)
                Capsule().stroke(LinearGradient(colors: [Theme.accentHighlight.opacity(0.7), .clear],
                                                startPoint: .top, endPoint: .center), lineWidth: 1)
                if isLast {
                    HStack(spacing: 10) {
                        Text("START")
                            .font(.system(size: 15, weight: .heavy))
                            .tracking(3)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                } else {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 19, weight: .bold))
                        .transition(.opacity)
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(width: isLast ? nil : 62, height: 62)
            .frame(maxWidth: isLast ? .infinity : nil)
            .shadow(color: Color(hex: Theme.palette.accent).opacity(0.35), radius: 16, y: 6)
            .background {
                if !isLast {
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.08), lineWidth: 2)
                        Circle().trim(from: 0, to: progress)
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 0.5), value: progress)
                    }
                    .padding(-8)
                }
            }
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(isLast ? "Start" : "Next")
    }
}

/// Soft accent light that drifts to a new position on each page.
private struct AmbientGlow: View {
    let page: Int
    private var center: UnitPoint {
        [UnitPoint(x: 0.5, y: 0.28), UnitPoint(x: 0.2, y: 0.3), UnitPoint(x: 0.8, y: 0.26),
         UnitPoint(x: 0.4, y: 0.34), UnitPoint(x: 0.5, y: 0.3)][min(page, 4)]
    }
    var body: some View {
        RadialGradient(colors: [Theme.accent.opacity(0.16), .clear], center: center, startRadius: 0, endRadius: 340)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 1.0), value: page)
            .allowsHitTesting(false)
    }
}

// MARK: - Page layout

private struct OnboardPage<Art: View>: View {
    let index: Int
    let current: Int
    let eyebrow: String
    let title: String
    let text: String
    @ViewBuilder var art: Art

    private var active: Bool { index == current }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            art
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(active ? 1 : 0.94)
                .opacity(active ? 1 : 0.3)
                .animation(.easeOut(duration: 0.6), value: active)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Text(String(format: "%02d", index + 1))
                        .font(.system(size: 11, weight: .heavy).monospacedDigit())
                        .foregroundStyle(Theme.accent)
                    Rectangle().fill(Theme.accent.opacity(0.5)).frame(width: 18, height: 1)
                    Text(eyebrow.uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .tracking(3)
                        .foregroundStyle(Theme.textMuted)
                }
                .offset(y: active ? 0 : 10)
                .opacity(active ? 1 : 0)
                .animation(.easeOut(duration: 0.5).delay(0.05), value: active)

                Text(title)
                    .font(.system(size: 36, weight: .bold))
                    .tracking(-1.1)
                    .foregroundStyle(Theme.text)
                    .padding(.top, 14)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: active ? 0 : 16)
                    .opacity(active ? 1 : 0)
                    .animation(.easeOut(duration: 0.55).delay(0.12), value: active)

                Text(text)
                    .font(.system(size: 15.5, weight: .regular))
                    .foregroundStyle(Theme.textMuted)
                    .lineSpacing(5)
                    .padding(.top, 14)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: active ? 0 : 16)
                    .opacity(active ? 1 : 0)
                    .animation(.easeOut(duration: 0.55).delay(0.2), value: active)
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 28)
    }
}

// MARK: - Colour page with live preview

/// Same layout as every other page: the illustration area holds the finish carousel
/// (swipe through remotes, the centred one is the choice), then the numbered eyebrow,
/// title and text.
private struct ColourPage: View {
    let active: Bool

    var body: some View {
        OnboardPage(index: 4, current: active ? 4 : -1,
                    eyebrow: "Your finish",
                    title: "Make it\nyours.",
                    text: "Choose the colour of your remote. You can change it any time in Settings.") {
            GeometryReader { geo in
                // Card + caption + hint (~160 pt) must fit the space left above the text.
                let card = min(300, max(180, geo.size.height - 165))
                ThemePicker(cardHeight: card, playsHint: active)
                    .padding(.horizontal, -28)      // let neighbouring cards bleed to the screen edges
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }
}

// MARK: - Animated illustrations

/// Page 1 — the remote at the centre, brand names orbiting slowly around it.
private struct HeroArt: View {
    private let brands = ["Samsung", "LG", "Roku", "Google TV", "Sony", "Vizio"]

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let spin = t.truncatingRemainder(dividingBy: 60) / 60 * 2 * .pi
            let float = sin(t * 1.2) * 4
            ZStack {
                ForEach([280.0, 210.0], id: \.self) { d in
                    Circle().stroke(Color.white.opacity(0.05), lineWidth: 1).frame(width: d, height: d)
                }
                Circle()
                    .trim(from: 0, to: 0.12)
                    .stroke(Theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 280, height: 280)
                    .rotationEffect(.radians(spin * 3))

                ForEach(Array(brands.enumerated()), id: \.offset) { i, name in
                    let a = Double(i) / Double(brands.count) * 2 * .pi + spin
                    Text(name)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(Capsule().fill(Theme.metalFill))
                        .overlay(Capsule().stroke(Theme.metalStroke))
                        .offset(x: cos(a) * 140, y: sin(a) * 140)
                }

                RemoteGlyph(progress: 1, complete: true)
                    .frame(width: 62, height: 152)
                    .offset(y: float)
            }
        }
    }
}

/// Page 2 — iPhone and TV, with a signal pulse travelling between them.
private struct ConnectArt: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let phase = (t.truncatingRemainder(dividingBy: 1.8)) / 1.8
            HStack(spacing: 0) {
                // iPhone
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.metalFill)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.metalStroke))
                    .overlay(Image(systemName: "av.remote").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.accent))
                    .frame(width: 62, height: 122)

                // Signal
                ZStack {
                    HStack(spacing: 7) {
                        ForEach(0..<9, id: \.self) { i in
                            Circle()
                                .fill(Theme.accent.opacity(dotOpacity(i, phase)))
                                .frame(width: 4, height: 4)
                        }
                    }
                    Image(systemName: "wifi")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.accent)
                        .padding(9)
                        .background(Circle().fill(Color.black))
                        .overlay(Circle().stroke(Theme.accent.opacity(0.35)))
                        .shadow(color: Theme.accent.opacity(0.5), radius: 10)
                        .offset(y: -36)
                }
                .frame(width: 110)

                // TV
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.wellTop, Theme.wellBottom], startPoint: .top, endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.metalStroke, lineWidth: 1.5))
                        .overlay(
                            RadialGradient(colors: [Theme.accent.opacity(0.25 + 0.15 * sin(t * 2)), .clear],
                                           center: .center, startRadius: 0, endRadius: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        )
                        .frame(width: 128, height: 80)
                    Capsule().fill(Color.white.opacity(0.12)).frame(width: 40, height: 3)
                }
            }
        }
    }

    private func dotOpacity(_ i: Int, _ phase: Double) -> Double {
        let pos = Double(i) / 8
        let d = abs(pos - phase)
        return 0.15 + 0.85 * max(0, 1 - d * 5)
    }
}

/// Page 3 — a TV screen showing a pairing code that types itself in.
private struct PairArt: View {
    let active: Bool
    private let code = Array("4E6F42")
    @State private var shown = 0

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.wellTop, Theme.wellBottom], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.metalStroke, lineWidth: 1.5))
                VStack(spacing: 10) {
                    Text("PAIRING CODE")
                        .font(.system(size: 9, weight: .bold)).tracking(3)
                        .foregroundStyle(Theme.textMuted)
                    HStack(spacing: 7) {
                        ForEach(Array(code.enumerated()), id: \.offset) { i, ch in
                            Text(String(ch))
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundStyle(i < shown ? Theme.text : .clear)
                                .frame(width: 30, height: 40)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .stroke(i == shown ? Theme.accent : Color.white.opacity(0.1), lineWidth: i == shown ? 1.5 : 1))
                                .scaleEffect(i == shown - 1 ? 1.06 : 1)
                                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: shown)
                        }
                    }
                }
            }
            .frame(width: 270, height: 150)
            .shadow(color: .black.opacity(0.7), radius: 20, y: 10)

            HStack(spacing: 8) {
                Image(systemName: shown >= code.count ? "checkmark.circle.fill" : "hand.tap")
                    .foregroundStyle(Theme.accent)
                Text(shown >= code.count ? "Paired" : "or press Allow on your TV")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(shown >= code.count ? Theme.text : Theme.textMuted)
            }
            .animation(.easeInOut, value: shown >= code.count)
        }
        .task(id: active) {
            guard active else { shown = 0; return }
            while !Task.isCancelled {
                shown = 0
                try? await Task.sleep(nanoseconds: 600_000_000)
                for i in 1...code.count {
                    guard !Task.isCancelled else { return }
                    shown = i
                    try? await Task.sleep(nanoseconds: 260_000_000)
                }
                try? await Task.sleep(nanoseconds: 1_800_000_000)
            }
        }
    }
}

/// Page 4 — three floating cards: touch, type, launch.
private struct FeaturesArt: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                card("hand.draw", "Touch", "Glide a cursor")
                    .rotationEffect(.degrees(-9))
                    .offset(x: -78, y: 22 + sin(t * 1.1) * 5)
                card("square.grid.2x2", "Launch", "Open any app")
                    .rotationEffect(.degrees(9))
                    .offset(x: 78, y: 22 + sin(t * 1.1 + 2) * 5)
                card("keyboard", "Type", "Search faster", highlighted: true)
                    .offset(y: -18 + sin(t * 1.1 + 1) * 5)
            }
        }
    }

    private func card(_ icon: String, _ title: String, _ sub: String, highlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(highlighted ? Theme.ink : Theme.accent)
                .frame(width: 46, height: 46)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(highlighted ? AnyShapeStyle(Theme.accentFill) : AnyShapeStyle(Color.white.opacity(0.05))))
            Spacer(minLength: 0)
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text)
            Text(sub).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.textMuted)
        }
        .padding(16)
        .frame(width: 136, height: 168, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.metalFill))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .stroke(highlighted ? Theme.accent.opacity(0.5) : Color.white.opacity(0.09), lineWidth: 1))
        .shadow(color: .black.opacity(0.7), radius: 18, y: 10)
    }
}
