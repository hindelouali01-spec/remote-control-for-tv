import SwiftUI

/// The navigation dial: a satin bezel with a fine engraved scale, four arrows and a centre OK.
/// Arrows auto-repeat while held. Colour is used sparingly — only the cardinal marks,
/// the OK ring and the pressed arrow pick up the accent.
struct NavigationDial: View {
    var size: CGFloat = 270
    let onKey: (RemoteKey) -> Void

    @State private var pressedArrow: RemoteKey?
    @State private var upPressed = false
    @State private var downPressed = false
    @State private var leftPressed = false
    @State private var rightPressed = false

    var body: some View {
        ZStack {
            // Bezel — brushed satin with light sweeping across it.
            Circle()
                .fill(AngularGradient(colors: [Color(hex: 0x2A2C31), Color(hex: 0x141518), Color(hex: 0x24262B),
                                               Color(hex: 0x111214), Color(hex: 0x2A2C31)],
                                      center: .center, angle: .degrees(-60)))
                .overlay(Circle().stroke(Theme.metalStroke, lineWidth: 1))
                .shadow(color: .black.opacity(0.75), radius: 24, y: 14)

            // Recessed track.
            Circle()
                .fill(LinearGradient(colors: [Theme.wellTop, Theme.wellBottom], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().stroke(Color.black.opacity(0.9), lineWidth: 1.5))
                .overlay(Circle().stroke(Color.white.opacity(0.05), lineWidth: 1).padding(1.5))
                .padding(size * 0.045)

            scale

            if let pressedArrow {
                Circle()
                    .trim(from: 0.7, to: 0.8)
                    .stroke(Theme.accent.opacity(0.22), style: StrokeStyle(lineWidth: size * 0.17, lineCap: .round))
                    .rotationEffect(rotation(for: pressedArrow))
                    .padding(size * 0.15)
                    .blur(radius: 10)
            }

            arrow(.up, "chevron.up", $upPressed).offset(y: -size * 0.32)
            arrow(.down, "chevron.down", $downPressed).offset(y: size * 0.32)
            arrow(.left, "chevron.left", $leftPressed).offset(x: -size * 0.32)
            arrow(.right, "chevron.right", $rightPressed).offset(x: size * 0.32)

            // Centre OK — satin graphite with a fine accent ring.
            VelourButton(accessibility: "OK", action: { onKey(.ok) }) {
                Text("OK")
                    .font(.system(size: 14, weight: .heavy))
                    .tracking(3)
                    .padding(.leading, 3.5)
            }
            .frame(width: size * 0.36, height: size * 0.36)
            .overlay(Circle().stroke(Theme.accent.opacity(0.55), lineWidth: 1).padding(-5))
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
    }

    /// 60 hairline minute marks with accent dots at the four arrows' positions.
    private var scale: some View {
        ZStack {
            ForEach(0..<60, id: \.self) { i in
                if i % 15 != 0 {
                    Rectangle()
                        .fill(Color.white.opacity(i % 5 == 0 ? 0.22 : 0.08))
                        .frame(width: 1, height: i % 5 == 0 ? 7 : 4)
                        .offset(y: -size * 0.415)
                        .rotationEffect(.degrees(Double(i) * 6))
                }
            }
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 4, height: 4)
                    .offset(y: -size * 0.415)
                    .rotationEffect(.degrees(Double(i) * 90))
            }
        }
    }

    private func rotation(for key: RemoteKey) -> Angle {
        switch key {
        case .up: return .degrees(0)
        case .right: return .degrees(90)
        case .down: return .degrees(180)
        default: return .degrees(270)
        }
    }

    private func arrow(_ key: RemoteKey, _ icon: String, _ pressed: Binding<Bool>) -> some View {
        Image(systemName: icon)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(pressed.wrappedValue ? Theme.accent : Theme.text.opacity(0.85))
            .scaleEffect(pressed.wrappedValue ? 0.88 : 1)
            .frame(width: size * 0.26, height: size * 0.26)
            .contentShape(Rectangle())
            .modifier(RepeatPress(pressed: pressed, action: { onKey(key) }))
            .onChange(of: pressed.wrappedValue) { _, on in
                withAnimation(.easeOut(duration: 0.15)) {
                    if on { pressedArrow = key } else if pressedArrow == key { pressedArrow = nil }
                }
            }
            .animation(.easeOut(duration: 0.12), value: pressed.wrappedValue)
            .accessibilityElement()
            .accessibilityLabel(String(describing: key).capitalized)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onKey(key) }
    }
}
