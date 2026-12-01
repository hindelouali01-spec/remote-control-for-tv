import SwiftUI

/// Shown on every launch: a remote assembles itself while a counter runs 0 → 100.
/// The ring around the dial traces the progress; buttons light up as it passes them.
struct LaunchSplash: View {
    let onFinish: () -> Void

    @State private var value = 0
    @State private var appeared = false
    @State private var done = false

    private var progress: Double { Double(value) / 100 }

    var body: some View {
        ZStack {
            VelourBackground()

            VStack(spacing: 0) {
                Spacer()

                RemoteGlyph(progress: progress, complete: done)
                    .frame(width: 118, height: 290)
                    .scaleEffect(appeared ? 1 : 0.92)
                    .opacity(appeared ? 1 : 0)

                Spacer().frame(height: 48)

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(value)")
                        .font(.system(size: 64, weight: .heavy, design: .default).monospacedDigit())
                        .tracking(-2)
                        .foregroundStyle(Theme.text)
                        .contentTransition(.numericText(value: Double(value)))
                    Text("%")
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(Theme.accent)
                }
                .frame(height: 74)

                // Hairline progress bar.
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(Theme.accent)
                        .frame(width: 180 * progress)
                        .shadow(color: Theme.accent.opacity(0.6), radius: 6)
                }
                .frame(width: 180, height: 2)
                .padding(.top, 14)

                Text(statusLine)
                    .font(.system(size: 10, weight: .bold))
                    .tracking(3)
                    .foregroundStyle(Theme.textMuted)
                    .padding(.top, 16)
                    .animation(.easeInOut(duration: 0.25), value: statusLine)

                Spacer()

                VStack(spacing: 6) {
                    Text(Brand.wordmark)
                        .font(.system(size: 20, weight: .black))
                        .tracking(6)
                        .foregroundStyle(Theme.text)
                    Text(Brand.wordmarkSubtitle)
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(5)
                        .foregroundStyle(Theme.accent)
                }
                .padding(.bottom, 28)
                .opacity(appeared ? 1 : 0)
            }
        }
        .task { await run() }
    }

    private var statusLine: String {
        switch value {
        case ..<30: return "WARMING UP"
        case ..<65: return "LOOKING FOR YOUR TV"
        case ..<100: return "ALMOST READY"
        default: return "READY"
        }
    }

    private func run() async {
        withAnimation(.easeOut(duration: 0.6)) { appeared = true }
        try? await Task.sleep(nanoseconds: 250_000_000)
        // 0 → 100 in 6 seconds: steady at first, easing gently into the final percent.
        // Per-step delay = 0.045 s + 0.06 s · t³  →  4.5 s + 1.5 s = 6.0 s in total.
        for i in 1...100 {
            withAnimation(.snappy(duration: 0.2)) { value = i }
            let t = Double(i) / 100
            let delay = 0.045 + 0.06 * pow(t, 3)
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { done = true }
        try? await Task.sleep(nanoseconds: 550_000_000)
        onFinish()
    }
}

/// A stylised remote that "assembles" as `progress` goes from 0 to 1.
struct RemoteGlyph: View {
    let progress: Double
    var complete = false

    private func lit(_ threshold: Double) -> Bool { progress >= threshold }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                // Body
                RoundedRectangle(cornerRadius: w * 0.5, style: .continuous)
                    .fill(Theme.metalFill)
                    .overlay(RoundedRectangle(cornerRadius: w * 0.5, style: .continuous)
                        .stroke(Theme.metalStroke, lineWidth: 1))
                    .shadow(color: complete ? Theme.accent.opacity(0.35) : .black.opacity(0.7),
                            radius: complete ? 30 : 20, y: 10)

                VStack(spacing: 0) {
                    // Power
                    Circle()
                        .fill(lit(0.12) ? AnyShapeStyle(Theme.accentFill) : AnyShapeStyle(Color.white.opacity(0.06)))
                        .frame(width: w * 0.2, height: w * 0.2)
                        .overlay(Image(systemName: "power")
                            .font(.system(size: w * 0.09, weight: .bold))
                            .foregroundStyle(lit(0.12) ? Theme.ink : Theme.textMuted))
                        .shadow(color: lit(0.12) ? Theme.accent.opacity(0.5) : .clear, radius: 8)
                        .padding(.top, w * 0.2)

                    // Dial with progress ring
                    ZStack {
                        Circle().fill(LinearGradient(colors: [Theme.wellTop, Theme.wellBottom], startPoint: .top, endPoint: .bottom))
                        Circle().stroke(Color.white.opacity(0.07), lineWidth: 2)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .shadow(color: Theme.accent.opacity(0.7), radius: 4)
                        Circle()
                            .fill(Theme.metalFill)
                            .overlay(Circle().stroke(lit(0.4) ? Theme.accent.opacity(0.7) : Color.white.opacity(0.08), lineWidth: 1))
                            .frame(width: w * 0.28, height: w * 0.28)
                    }
                    .frame(width: w * 0.66, height: w * 0.66)
                    .padding(.top, w * 0.18)

                    // Button grid
                    HStack(spacing: w * 0.12) {
                        dot(0.5); dot(0.58)
                    }
                    .padding(.top, w * 0.18)
                    HStack(spacing: w * 0.12) {
                        dot(0.66); dot(0.74)
                    }
                    .padding(.top, w * 0.1)

                    // Rockers
                    HStack(spacing: w * 0.16) {
                        pill(0.82); pill(0.9)
                    }
                    .padding(.top, w * 0.16)

                    Spacer()
                }
            }
        }
    }

    private func dot(_ t: Double) -> some View {
        Circle()
            .fill(lit(t) ? Color.white.opacity(0.9) : Color.white.opacity(0.07))
            .frame(width: 12, height: 12)
            .shadow(color: lit(t) ? Theme.accent.opacity(0.8) : .clear, radius: 5)
            .animation(.easeOut(duration: 0.25), value: lit(t))
    }

    private func pill(_ t: Double) -> some View {
        Capsule()
            .fill(lit(t) ? Theme.accent.opacity(0.9) : Color.white.opacity(0.07))
            .frame(width: 12, height: 34)
            .shadow(color: lit(t) ? Theme.accent.opacity(0.6) : .clear, radius: 5)
            .animation(.easeOut(duration: 0.25), value: lit(t))
    }
}
