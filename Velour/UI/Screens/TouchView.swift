import SwiftUI

struct TouchView: View {
    @Environment(RemoteSession.self) private var session
    @Binding var tab: VelourTab
    @State private var showKeyboard = false
    /// On TVs with a real pointer (LG webOS) the pad works as a mouse by default.
    @AppStorage("velour.pointerMode") private var pointerPreferred = true
    @State private var touch: CGPoint?
    @State private var trail: [CGPoint] = []
    @State private var lastDrag: CGSize = .zero
    @State private var carry: CGSize = .zero
    @State private var touchStart: Date?
    @State private var scrollLast: CGFloat?
    @State private var scrollCarry: CGFloat = 0

    private var supportsPointer: Bool { session.capabilities.contains(.pointer) }
    private var pointerMode: Bool { supportsPointer && pointerPreferred }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(number: 2, plain: "The", italic: "Touch") {
                if supportsPointer {
                    VelourButton(finish: pointerMode ? .accent : .metal,
                                 accessibility: pointerMode ? "Mouse on" : "Mouse off",
                                 action: {
                                     UISelectionFeedbackGenerator().selectionChanged()
                                     pointerPreferred.toggle()
                                 }) {
                        Image(systemName: pointerMode ? "cursorarrow.motionlines" : "hand.draw")
                            .font(.system(size: 17, weight: pointerMode ? .semibold : .regular))
                    }
                    .frame(width: 46, height: 46)
                }
                HeaderButton(icon: "keyboard", label: "Keyboard") { showKeyboard = true }
            }

            ConnectionChip(session: session) { tab = .rooms }
                .padding(.top, 20)

            pad
                .padding(.horizontal, 26)
                .padding(.top, 18)

            HStack(spacing: 14) {
                small("arrow.uturn.backward", "Back") { session.press(.back) }
                small("house", "Home") { session.press(.home) }
                small("speaker.slash", "Mute") { session.press(.mute) }
                small("info.circle", "Info") { session.press(.info) }
            }
            .padding(.horizontal, 26)
            .padding(.top, 18)

            MediaStrip()
                .padding(.top, 14)

            Spacer(minLength: 110)
        }
        .sheet(isPresented: $showKeyboard) { KeyboardSheet() }
    }

    private var pad: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(RadialGradient(colors: [Theme.accent.opacity(0.12), .clear],
                                         center: UnitPoint(x: 0.55, y: 0.4), startRadius: 0, endRadius: 260))
                    .background(RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.cardTop, Theme.surfaceDeep], startPoint: .top, endPoint: .bottom)))
                    .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))

                // Dot grid
                Canvas { ctx, size in
                    let step: CGFloat = 22
                    var y = step / 2
                    while y < size.height {
                        var x = step / 2
                        while x < size.width {
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)),
                                     with: .color(Theme.accent.opacity(0.18)))
                            x += step
                        }
                        y += step
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))

                if trail.count > 1 {
                    Path { p in p.addLines(trail) }
                        .stroke(LinearGradient(colors: [Theme.accent.opacity(0), Theme.accentLight], startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                if let touch {
                    Circle()
                        .fill(Theme.accentFill)
                        .frame(width: 46, height: 46)
                        .shadow(color: Theme.accentLight.opacity(0.5), radius: 20)
                        .background(Circle().fill(Theme.accent.opacity(0.12)).frame(width: 78, height: 78))
                        .background(Circle().fill(Theme.accent.opacity(0.05)).frame(width: 120, height: 120))
                        .position(touch)
                }

                VStack {
                    if pointerMode {
                        HStack(spacing: 6) {
                            Image(systemName: "cursorarrow").font(.system(size: 10, weight: .semibold))
                            Caption("Mouse", color: Theme.accent, size: 9, spacing: 3)
                        }
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Theme.accent.opacity(0.1)))
                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.3)))
                        .padding(.top, 14)
                    }
                    Spacer()
                    Caption(pointerMode ? "Drag to move · Tap to click" : "Swipe · Tap · Hold for home",
                            spacing: 3.5)
                        .padding(.bottom, 18)
                }
            }
            .contentShape(Rectangle())
            .gesture(touchGesture)
            .overlay(alignment: .trailing) {
                if pointerMode { scrollRail }
            }
        }
        .frame(height: 270)
        .onChange(of: pointerMode) { _, on in
            // Wake the TV's cursor so it's visible right away.
            if on { session.movePointer(dx: 1, dy: 0) }
        }
        .onAppear { if pointerMode { session.movePointer(dx: 1, dy: 0) } }
    }

    /// Vertical strip on the right edge of the pad: drag to scroll web pages and lists.
    private var scrollRail: some View {
        ZStack {
            Capsule()
                .fill(Theme.accent.opacity(scrollLast == nil ? 0.06 : 0.16))
                .overlay(Capsule().strokeBorder(Theme.hairline))
            VStack(spacing: 6) {
                Image(systemName: "chevron.up")
                Image(systemName: "line.3.horizontal")
                Image(systemName: "chevron.down")
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.accent.opacity(0.8))
        }
        .frame(width: 30)
        .padding(.vertical, 18)
        .padding(.trailing, 10)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let y = v.location.y
                    defer { scrollLast = y }
                    guard let last = scrollLast else { return }
                    // Natural scrolling: finger up → page moves up.
                    scrollCarry += (last - y) * 0.35
                    let step = scrollCarry.rounded(.towardZero)
                    if step != 0 {
                        scrollCarry -= step
                        session.scroll(dy: Double(step))
                    }
                }
                .onEnded { _ in scrollLast = nil; scrollCarry = 0 }
        )
        .accessibilityLabel("Scroll")
    }

    /// One gesture handles everything so taps, holds, swipes and mouse moves never fight each other.
    private var touchGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if touchStart == nil { touchStart = Date(); carry = .zero; lastDrag = .zero }
                let moved = hypot(v.translation.width, v.translation.height)
                if moved > 3 {
                    touch = v.location
                    trail.append(v.location)
                    if trail.count > 24 { trail.removeFirst(trail.count - 24) }
                }
                guard pointerMode else { return }
                let rawX = v.translation.width - lastDrag.width
                let rawY = v.translation.height - lastDrag.height
                lastDrag = v.translation
                // Acceleration: slow movements are precise, fast flicks cross the screen.
                let speed = hypot(rawX, rawY)
                let gain = 1.4 + min(2.6, speed / 10)
                let x = rawX * gain + carry.width
                let y = rawY * gain + carry.height
                let sx = x.rounded(.towardZero), sy = y.rounded(.towardZero)
                carry = CGSize(width: x - sx, height: y - sy)
                if sx != 0 || sy != 0 { session.movePointer(dx: Double(sx), dy: Double(sy)) }
            }
            .onEnded { v in
                let held = Date().timeIntervalSince(touchStart ?? Date())
                let dx = v.translation.width, dy = v.translation.height
                let distance = max(abs(dx), abs(dy))
                touchStart = nil
                lastDrag = .zero

                if distance < 8 {
                    // A tap (or a hold).
                    if pointerMode {
                        session.pointerClick()
                    } else if held > 0.5 {
                        session.press(.home)
                    } else {
                        session.press(.ok)
                    }
                } else if !pointerMode {
                    // Longer / faster swipes move several steps.
                    let speed = max(abs(v.predictedEndTranslation.width), abs(v.predictedEndTranslation.height))
                    let steps = min(5, max(1, Int(distance / 90) + (speed > 600 ? 1 : 0)))
                    let key: RemoteKey = abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)
                    Task { @MainActor in
                        for _ in 0..<steps {
                            session.press(key)
                            try? await Task.sleep(nanoseconds: 90_000_000)
                        }
                    }
                }
                withAnimation(.easeOut(duration: 0.35)) { touch = nil; trail = [] }
            }
    }

    private func small(_ icon: String, _ label: String, repeats: Bool = false, action: @escaping () -> Void) -> some View {
        VelourButton(shape: AnyShape(Capsule()), repeats: repeats, accessibility: label, action: action) {
            Image(systemName: icon).font(.system(size: 18))
        }
        .frame(height: 52)
    }
}
