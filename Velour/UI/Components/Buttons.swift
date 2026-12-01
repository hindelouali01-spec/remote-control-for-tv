import SwiftUI

enum ButtonFinish { case metal, accent }

/// The visual face shared by every Velour button: satin graphite (or satin accent) with a
/// machined top edge. Restrained shadows — elegance comes from precision, not gloss.
struct ButtonFace<Label: View>: View {
    let finish: ButtonFinish
    let shape: AnyShape
    let pressed: Bool
    let label: Label

    var body: some View {
        ZStack {
            shape.fill(finish == .accent ? AnyShapeStyle(Theme.accentFill) : AnyShapeStyle(Theme.metalFill))
            if finish == .accent {
                // Fine highlight on the upper rim, like polished lacquer.
                shape.stroke(LinearGradient(colors: [Theme.accentHighlight.opacity(0.75), .clear],
                                            startPoint: .top, endPoint: .center), lineWidth: 1)
            } else {
                shape.stroke(Theme.metalStroke, lineWidth: 1)
            }
            if pressed {
                shape.fill(Color.white.opacity(finish == .accent ? 0.0 : 0.05))
                shape.fill(Color.black.opacity(finish == .accent ? 0.12 : 0.0))
            }
            label
                .foregroundStyle(finish == .accent ? Theme.ink : (pressed ? Theme.accent : Theme.text.opacity(0.92)))
        }
        .compositingGroup()
        .shadow(color: finish == .accent ? Color(hex: Theme.palette.accent).opacity(pressed ? 0.15 : 0.32) : .black.opacity(0.6),
                radius: pressed ? 4 : 10, y: pressed ? 2 : 5)
        .scaleEffect(pressed ? 0.96 : 1)
        .animation(.spring(response: 0.2, dampingFraction: 0.7), value: pressed)
        .contentShape(shape)
    }
}

private struct FaceStyle: ButtonStyle {
    let finish: ButtonFinish
    let shape: AnyShape
    func makeBody(configuration: Configuration) -> some View {
        ButtonFace(finish: finish, shape: shape, pressed: configuration.isPressed, label: configuration.label)
    }
}

/// Velour button. Regular buttons fire on release (scroll-friendly, like any iOS button).
/// `repeats: true` buttons (arrows, volume, delete) fire on touch-down and keep firing while held.
struct VelourButton<Label: View>: View {
    var finish: ButtonFinish = .metal
    var shape: AnyShape = AnyShape(Circle())
    var repeats = false
    var accessibility: String
    let action: () -> Void
    @ViewBuilder var label: Label

    @State private var pressed = false

    var body: some View {
        if repeats {
            ButtonFace(finish: finish, shape: shape, pressed: pressed, label: label)
                .modifier(RepeatPress(pressed: $pressed, action: action))
                .accessibilityElement()
                .accessibilityLabel(accessibility)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { action() }
        } else {
            Button(action: action) { label }
                .buttonStyle(FaceStyle(finish: finish, shape: shape))
                .accessibilityLabel(accessibility)
        }
    }
}

/// Round icon button with a caption underneath ("POWER", "BACK"…).
struct CaptionedButton: View {
    let icon: String
    let caption: String
    var finish: ButtonFinish = .metal
    var size: CGFloat = 60
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            VelourButton(finish: finish, accessibility: caption, action: action) {
                Image(systemName: icon).font(.system(size: size * 0.32, weight: finish == .accent ? .semibold : .regular))
            }
            .frame(width: size, height: size)
            Caption(caption)
        }
    }
}

/// Small circular header button.
struct HeaderButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    var body: some View {
        VelourButton(accessibility: label, action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium))
        }
        .frame(width: 44, height: 44)
    }
}

/// Fires on touch-down and keeps firing while held (volume, channel, arrows, delete).
struct RepeatPress: ViewModifier {
    @Binding var pressed: Bool
    let action: () -> Void
    @State private var task: Task<Void, Never>?

    func body(content: Content) -> some View {
        content.gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed else { return }
                    pressed = true
                    action()
                    task = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 420_000_000)
                        while !Task.isCancelled && pressed {
                            action()
                            try? await Task.sleep(nanoseconds: 110_000_000)
                        }
                    }
                }
                .onEnded { _ in
                    pressed = false
                    task?.cancel(); task = nil
                }
        )
    }
}

/// Vertical VOL / CH rocker: one satin capsule, two press zones, engraved label in the middle.
struct Rocker: View {
    let title: String
    let upIcon: String
    let downIcon: String
    let up: () -> Void
    let down: () -> Void

    @State private var upPressed = false
    @State private var downPressed = false

    var body: some View {
        VStack(spacing: 0) {
            half(icon: upIcon, pressed: $upPressed, action: up, label: "\(title) up", top: true)
            HStack(spacing: 6) {
                Rectangle().fill(Theme.hairline).frame(width: 10, height: 1)
                Text(title.uppercased())
                    .font(.system(size: 9.5, weight: .heavy))
                    .tracking(2.5)
                    .foregroundStyle(Theme.accent)
                Rectangle().fill(Theme.hairline).frame(width: 10, height: 1)
            }
            .frame(height: 20)
            half(icon: downIcon, pressed: $downPressed, action: down, label: "\(title) down", top: false)
        }
        .frame(width: 62, height: 136)
        .background(Capsule().fill(Theme.metalFill))
        .overlay(Capsule().stroke(Theme.metalStroke, lineWidth: 1))
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.6), radius: 10, y: 5)
    }

    private func half(icon: String, pressed: Binding<Bool>, action: @escaping () -> Void,
                      label: String, top: Bool) -> some View {
        ZStack {
            if pressed.wrappedValue {
                LinearGradient(colors: [Theme.accent.opacity(0.18), .clear],
                               startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
            }
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(pressed.wrappedValue ? Theme.accent : Theme.text.opacity(0.92))
                .scaleEffect(pressed.wrappedValue ? 0.9 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .modifier(RepeatPress(pressed: pressed, action: action))
        .animation(.easeOut(duration: 0.15), value: pressed.wrappedValue)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// Wide accent call-to-action ("BEGIN", "CONNECT").
struct GoldCapsuleButton: View {
    let title: String
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if busy {
                    ProgressView().tint(Theme.ink)
                } else {
                    Text(title.uppercased())
                        .font(.system(size: 15, weight: .heavy))
                        .tracking(3)
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(Capsule().fill(Theme.accentLinear))
            .overlay(Capsule().stroke(LinearGradient(colors: [Theme.accentHighlight.opacity(0.7), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
            .shadow(color: Color(hex: Theme.palette.accent).opacity(0.3), radius: 14, y: 6)
        }
        .buttonStyle(PressScaleStyle())
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

/// Dark rounded card with a fine hairline.
struct Card<Content: View>: View {
    var radius: CGFloat = 26
    var highlighted = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(highlighted
                          ? AnyShapeStyle(LinearGradient(colors: [Theme.accent.opacity(0.16), Theme.surfaceDeep.opacity(0.9)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(LinearGradient(colors: [Theme.cardTop.opacity(0.9), Theme.surfaceDeep.opacity(0.9)],
                                                         startPoint: .top, endPoint: .bottom)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(highlighted ? Theme.accentLight.opacity(0.45) : Theme.hairline, lineWidth: 1)
            )
    }
}
