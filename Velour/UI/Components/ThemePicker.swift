import SwiftUI

/// Finish selector presented like a watch-face gallery: a swipeable carousel of
/// cards, each a miniature remote in one finish. The centred card is the choice —
/// the preview *is* the picker. Neighbouring cards peek in, smaller, dimmed and
/// turned slightly in 3D. Tapping a side card glides it to the centre.
struct ThemePicker: View {
    /// Height of a card. The carousel adds room above and below for shadows.
    var cardHeight: CGFloat = 290
    var showsCaption = true
    /// When true (onboarding), a hand demonstrates the swipe twice, then the carousel
    /// glides back to where it started, and a "Swipe to discover" hint is shown.
    var playsHint = false

    private var store: ThemeStore { ThemeStore.shared }
    @State private var selection: String? = ThemeStore.shared.palette.id

    // Swipe demo
    @State private var handVisible = false
    @State private var handPressed = false
    @State private var handX: CGFloat = 60
    // Live horizontal scroll offset of the carousel (iOS 18+). While the hand is
    // "attached", its position is derived from this every frame, so it can never drift.
    @State private var scrollX: CGFloat = 0
    @State private var handAttached = false
    @State private var handBaseX: CGFloat = 0
    @State private var scrollBaseX: CGFloat = 0
    private var liveHandX: CGFloat { handAttached ? handBaseX - (scrollX - scrollBaseX) : handX }
    @State private var demoRunning = false
    @State private var demoTarget: String?
    @State private var userTouched = false

    private var cardWidth: CGFloat { cardHeight * 0.66 }

    private var current: AccentPalette { AccentPalette.byID(selection) }
    private var currentIndex: Int { AccentPalette.all.firstIndex { $0.id == current.id } ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(AccentPalette.all) { p in
                            FinishCard(palette: p, selected: p.id == selection)
                                .frame(width: cardWidth, height: cardHeight)
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1 : 0.84)
                                        .opacity(phase.isIdentity ? 1 : 0.45)
                                        .rotation3DEffect(.degrees(phase.value * -14), axis: (x: 0, y: 1, z: 0),
                                                          perspective: 0.6)
                                }
                                .onTapGesture {
                                    stopDemo()
                                    withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { selection = p.id }
                                }
                                .accessibilityElement()
                                .accessibilityLabel("\(p.name) finish")
                                .accessibilityAddTraits(p.id == selection ? [.isButton, .isSelected] : .isButton)
                                .id(p.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, max(0, (geo.size.width - cardWidth) / 2), for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $selection, anchor: .center)
                .scrollClipDisabled()
                .modifier(ScrollInteractionDetector { stopDemo() })
                .modifier(ScrollOffsetReader(offset: $scrollX))
                .frame(height: geo.size.height)
                .overlay { hand }
            }
            .frame(height: cardHeight + 24)

            if showsCaption {
                VStack(spacing: 6) {
                    Text(current.name)
                        .font(.system(size: 24, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(Theme.text)
                        .contentTransition(.opacity)
                    Text(Self.tagline(for: current))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Theme.textMuted)
                        .contentTransition(.opacity)
                    Text(String(format: "%02d / %02d", currentIndex + 1, AccentPalette.all.count))
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .tracking(2)
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 4)
                        .contentTransition(.numericText(value: Double(currentIndex)))

                    if playsHint {
                        SwipeHint()
                            .padding(.top, 12)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: selection)
                .padding(.top, 10)
            }
        }
        .onChange(of: selection) { _, id in
            if demoRunning, let id, id != demoTarget { stopDemo() }
            guard let id, id != store.palette.id else { return }
            if !demoRunning { UISelectionFeedbackGenerator().selectionChanged() }
            withAnimation(.easeInOut(duration: 0.45)) { store.palette = AccentPalette.byID(id) }
        }
        .task(id: playsHint) {
            guard playsHint else { return }
            await runDemo()
        }
    }

    // MARK: Swipe demo

    /// A hand that presses on the centre card and drags it to the left.
    private var hand: some View {
        Image(systemName: "hand.point.up.left.fill")
            .font(.system(size: 38, weight: .regular))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 10, y: 4)
            .overlay(alignment: .topLeading) {
                // Touch ripple under the fingertip.
                Circle()
                    .fill(Color.white.opacity(handPressed ? 0.28 : 0))
                    .frame(width: handPressed ? 26 : 10, height: handPressed ? 26 : 10)
                    .offset(x: -8, y: -8)
            }
            .scaleEffect(handPressed ? 0.88 : 1)
            // Fingertip rests on the card body, just below the dial.
            .offset(x: liveHandX, y: cardHeight * 0.12)
            .opacity(handVisible ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func stopDemo() {
        guard !userTouched else { return }
        userTouched = true
        demoRunning = false
        withAnimation(.easeOut(duration: 0.2)) { handVisible = false; handPressed = false }
    }

    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        return !Task.isCancelled && !userTouched
    }

    /// Two demonstration swipes, then back to the starting finish.
    private func runDemo() async {
        guard !userTouched else { return }
        let ids = AccentPalette.all.map(\.id)
        let start = ids.firstIndex(of: selection ?? ids[0]) ?? 0
        // Go forward if there's room for two swipes, otherwise backward.
        let forward = start + 2 < ids.count
        guard await pause(1.0) else { return }
        demoRunning = true
        defer {
            demoRunning = false
            if handVisible { withAnimation(.easeOut(duration: 0.2)) { handVisible = false; handPressed = false } }
        }

        // One card step = card width + the 14 pt gap. The hand travels exactly that far,
        // on exactly the same curve and duration as the scroll, so the card stays
        // "under the finger" for the whole drag.
        let travel = cardWidth + 14
        let drag = Animation.timingCurve(0.45, 0, 0.25, 1, duration: 0.7)

        for step in 1...2 {
            let target = ids[forward ? start + step : start - step]
            // Finger lands on the right half of the centre card (left half when going back).
            handX = forward ? travel * 0.42 : -travel * 0.42
            handPressed = false
            withAnimation(.easeOut(duration: 0.25)) { handVisible = true }
            guard await pause(0.35) else { return }
            withAnimation(.easeOut(duration: 0.15)) { handPressed = true }
            guard await pause(0.2) else { return }

            // Drag: the carousel scrolls, and the hand rides on its live offset.
            demoTarget = target
            if #available(iOS 18.0, *) {
                handBaseX = handX
                scrollBaseX = scrollX
                handAttached = true
                withAnimation(drag) { selection = target }
                guard await pause(0.85) else { handAttached = false; return }
                handX = liveHandX
                handAttached = false
            } else {
                withAnimation(drag) {
                    handX -= forward ? travel : -travel
                    selection = target
                }
                guard await pause(0.72) else { return }
            }

            // Lift off.
            withAnimation(.easeOut(duration: 0.18)) { handPressed = false }
            withAnimation(.easeOut(duration: 0.3).delay(0.12)) { handVisible = false }
            guard await pause(0.8) else { return }
        }

        // Demo done — glide back to the first card.
        guard await pause(0.3) else { return }
        demoRunning = false      // the glide back passes through a card; that's not the user
        withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: 0.9)) { selection = ids[0] }
    }

    static func tagline(for p: AccentPalette) -> String {
        switch p.id {
        case "navy": return "Midnight calm. Timeless."
        case "red": return "Bold, and made to be noticed."
        case "yellow": return "Bright, warm and full of energy."
        case "green": return "Deep and quietly luxurious."
        case "white": return "Pure, minimal, effortless."
        default: return ""
        }
    }
}

/// A miniature remote rendered in one finish. Drawn from the palette directly (not the
/// app-wide theme) so every card in the carousel shows its own colour.
/// Designed at 190 × 290 and scaled to fit.
struct FinishCard: View {
    let palette: AccentPalette
    var selected = false

    private var accent: Color { Color(hex: palette.onDark) }
    private var fill: LinearGradient {
        LinearGradient(colors: [Color(hex: palette.light), Color(hex: palette.accent), Color(hex: palette.deep)],
                       startPoint: .top, endPoint: .bottom)
    }
    private let graphite = LinearGradient(colors: [Color(hex: 0x232428), Color(hex: 0x16171A), Color(hex: 0x101113)],
                                          startPoint: .top, endPoint: .bottom)
    private let rim = LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom)

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.height / 290
            content
                .frame(width: 190, height: 290)
                .scaleEffect(s)
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var content: some View {
        ZStack {
            // Card
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x16171B), Color(hex: 0x0A0A0C)], startPoint: .top, endPoint: .bottom))
            RadialGradient(colors: [accent.opacity(0.22), .clear], center: UnitPoint(x: 0.5, y: 0.0),
                           startRadius: 0, endRadius: 170)
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(selected ? accent.opacity(0.75) : Color.white.opacity(0.09), lineWidth: selected ? 1.2 : 1)

            VStack(spacing: 0) {
                // Top row: Power (filled with the finish) + two graphite keys
                HStack(spacing: 14) {
                    key(filled: true, icon: "power")
                    key(filled: false, icon: "rectangle.on.rectangle")
                    key(filled: false, icon: "speaker.slash")
                }
                .padding(.top, 24)

                // Dial
                ZStack {
                    Circle().fill(AngularGradient(colors: [Color(hex: 0x2A2C31), Color(hex: 0x141518), Color(hex: 0x24262B),
                                                           Color(hex: 0x111214), Color(hex: 0x2A2C31)],
                                                  center: .center, angle: .degrees(-60)))
                    Circle().stroke(rim, lineWidth: 1)
                    Circle()
                        .fill(LinearGradient(colors: [Color(hex: 0x121316), Color(hex: 0x060607)], startPoint: .top, endPoint: .bottom))
                        .padding(5)
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(accent).frame(width: 3.5, height: 3.5)
                            .offset(y: -43)
                            .rotationEffect(.degrees(Double(i) * 90))
                    }
                    ForEach(["chevron.up", "chevron.right", "chevron.down", "chevron.left"].indices, id: \.self) { i in
                        Image(systemName: ["chevron.up", "chevron.right", "chevron.down", "chevron.left"][i])
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.8))
                            .offset(x: [0, 31, 0, -31][i], y: [-31, 0, 31, 0][i])
                    }
                    Circle().fill(graphite).frame(width: 36, height: 36)
                        .overlay(Circle().stroke(rim, lineWidth: 1))
                        .overlay(Text("OK").font(.system(size: 8.5, weight: .heavy)).tracking(1).foregroundStyle(.white))
                    Circle().stroke(accent.opacity(0.7), lineWidth: 1).frame(width: 46, height: 46)
                }
                .frame(width: 108, height: 108)
                .shadow(color: .black.opacity(0.7), radius: 10, y: 6)
                .padding(.top, 22)

                // Rockers
                HStack {
                    rocker("VOL", "plus", "minus")
                    Spacer()
                    HStack(spacing: 8) {
                        key(filled: false, icon: "arrow.uturn.backward", size: 24)
                        key(filled: false, icon: "house", size: 24)
                    }
                    Spacer()
                    rocker("CH", "chevron.up", "chevron.down")
                }
                .padding(.horizontal, 22)
                .padding(.top, 20)

                Spacer(minLength: 0)
            }
        }
        .frame(width: 190, height: 290)
        .shadow(color: selected ? Color(hex: palette.accent).opacity(0.35) : .black.opacity(0.6),
                radius: selected ? 24 : 14, y: 10)
    }

    private func key(filled: Bool, icon: String, size: CGFloat = 32) -> some View {
        ZStack {
            Circle().fill(filled ? AnyShapeStyle(fill) : AnyShapeStyle(graphite))
            Circle().stroke(filled ? AnyShapeStyle(LinearGradient(colors: [Color(hex: palette.highlight).opacity(0.7), .clear],
                                                                  startPoint: .top, endPoint: .center))
                                   : AnyShapeStyle(rim), lineWidth: 1)
            Image(systemName: icon)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(filled ? Color(hex: palette.ink) : Color.white.opacity(0.85))
        }
        .frame(width: size, height: size)
        .shadow(color: filled ? Color(hex: palette.accent).opacity(0.45) : .black.opacity(0.5), radius: 6, y: 3)
    }

    private func rocker(_ title: String, _ up: String, _ down: String) -> some View {
        VStack(spacing: 0) {
            Image(systemName: up).font(.system(size: 9, weight: .bold)).frame(height: 22)
            Text(title).font(.system(size: 6, weight: .heavy)).tracking(1).foregroundStyle(accent).frame(height: 12)
            Image(systemName: down).font(.system(size: 9, weight: .bold)).frame(height: 22)
        }
        .foregroundStyle(Color.white.opacity(0.85))
        .frame(width: 28, height: 62)
        .background(Capsule().fill(graphite))
        .overlay(Capsule().stroke(rim, lineWidth: 1))
    }
}

/// "Swipe to discover the finishes" with a gently nudging swipe glyph.
private struct SwipeHint: View {
    @State private var nudge = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.draw")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .offset(x: nudge ? -4 : 4)
            Text("Swipe to discover the finishes")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(Color.white.opacity(0.05)))
        .overlay(Capsule().stroke(Color.white.opacity(0.08)))
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { nudge = true }
        }
    }
}

/// Calls `onInteract` when the user's finger starts scrolling (iOS 18+).
/// Unlike a drag gesture, this observes the scroll view without stealing its swipe.
private struct ScrollInteractionDetector: ViewModifier {
    let onInteract: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                if phase == .interacting { onInteract() }
            }
        } else {
            content
        }
    }
}

/// Publishes the scroll view's horizontal content offset on every frame (iOS 18+).
private struct ScrollOffsetReader: ViewModifier {
    @Binding var offset: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.x
            } action: { _, new in
                offset = new
            }
        } else {
            content
        }
    }
}
