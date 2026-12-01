import SwiftUI

import Observation

/// A colour finish the user can pick in Settings. Background stays black; the accent
/// colours the polished buttons (Power, OK…), icons, captions and highlights.
struct AccentPalette: Identifiable, Equatable {
    let id: String
    let name: String
    let accent: UInt32       // base colour of polished buttons
    let light: UInt32        // top of the satin gradient
    let deep: UInt32         // bottom of the satin gradient
    let highlight: UInt32    // specular edge
    let shadow: UInt32       // darkest tone
    let ink: UInt32          // text / symbols on a filled accent button
    let onDark: UInt32       // legible version of the colour for icons & text on black
    let warm: Bool = false

    static let all: [AccentPalette] = [
        .init(id: "navy", name: "Dark Blue", accent: 0x1F3C8C, light: 0x3558B8, deep: 0x142A66,
              highlight: 0x6F8FE0, shadow: 0x0A1638, ink: 0xFFFFFF, onDark: 0x7FA0F2),
        .init(id: "red", name: "Red", accent: 0xD62B32, light: 0xF0565B, deep: 0x9E151B,
              highlight: 0xFF9EA1, shadow: 0x560A0E, ink: 0xFFFFFF, onDark: 0xFF6166),
        .init(id: "yellow", name: "Yellow", accent: 0xF2C200, light: 0xFFDB4D, deep: 0xC29700,
              highlight: 0xFFF1B3, shadow: 0x6B5300, ink: 0x1A1400, onDark: 0xF5CA2E),
        .init(id: "green", name: "Dark Green", accent: 0x1E6B47, light: 0x2E8C5E, deep: 0x134A31,
              highlight: 0x6FBF95, shadow: 0x072617, ink: 0xFFFFFF, onDark: 0x5CC28E),
        .init(id: "white", name: "White", accent: 0xEDEDED, light: 0xFFFFFF, deep: 0xC4C4C6,
              highlight: 0xFFFFFF, shadow: 0x8C8C90, ink: 0x0E0E10, onDark: 0xEDEDED),
    ]

    static func byID(_ id: String?) -> AccentPalette {
        all.first { $0.id == id } ?? all[0]
    }
}

/// Holds the chosen palette. Views re-draw automatically when it changes because
/// every `Theme` colour reads through this observable object.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()
    private static let key = "velour.accent"

    var palette: AccentPalette {
        didSet { UserDefaults.standard.set(palette.id, forKey: Self.key) }
    }

    private init() {
        palette = AccentPalette.byID(UserDefaults.standard.string(forKey: Self.key))
    }
}

/// Velour design tokens. Black base; the accent comes from the user's chosen palette.
enum Theme {
    static var palette: AccentPalette { ThemeStore.shared.palette }

    // Pure black base with neutral graphite surfaces.
    static let background = Color(hex: 0x000000)
    static let surface = Color(hex: 0x111113)
    static let surfaceRaised = Color(hex: 0x1E1F23)
    static let surfaceDeep = Color(hex: 0x08080A)
    static let ringLight = Color(hex: 0x2A2C31)
    static let ringDark = Color(hex: 0x141518)
    static let wellTop = Color(hex: 0x121316)
    static let wellBottom = Color(hex: 0x060607)
    static let cardTop = Color(hex: 0x141518)

    /// Legible accent for icons, captions and strokes on black.
    static var accent: Color { Color(hex: palette.onDark) }
    static var accentLight: Color { Color(hex: palette.onDark) }
    static var accentDeep: Color { Color(hex: palette.deep) }
    static var accentHighlight: Color { Color(hex: palette.highlight) }
    static var accentShadow: Color { Color(hex: palette.shadow) }

    static let text = Color(hex: 0xF3F3F5)
    static let textMuted = Color(hex: 0x8E9099)
    static var ink: Color { Color(hex: palette.ink) }
    /// Neutral hairline — reads as precision engraving, independent of the accent.
    static let hairline = Color.white.opacity(0.09)
    static var success: Color { accent }

    /// Satin fill for the primary button (Power, Begin…): lit from the top, no plastic gloss.
    static var accentFill: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color(hex: palette.light), location: 0),
            .init(color: Color(hex: palette.accent), location: 0.45),
            .init(color: Color(hex: palette.deep), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    static var accentLinear: LinearGradient { accentFill }

    /// Satin graphite for every other button.
    static var metalFill: LinearGradient {
        LinearGradient(colors: [Color(hex: 0x232428), Color(hex: 0x16171A), Color(hex: 0x101113)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// Light catching the top edge only — the "machined" look.
    static var metalStroke: LinearGradient {
        LinearGradient(stops: [
            .init(color: .white.opacity(0.16), location: 0),
            .init(color: .white.opacity(0.04), location: 0.5),
            .init(color: .white.opacity(0.02), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    // Typography
    /// Strong display type: SF Pro Display, bold, tight. `italic` is kept for call-site
    /// compatibility and now means "secondary display" (semibold) — no slanted text.
    static func display(_ size: CGFloat, italic: Bool = false) -> Font {
        .system(size: size, weight: italic ? .semibold : .bold, design: .default)
    }

    static func eyebrow(_ size: CGFloat = 10) -> Font {
        .system(size: size, weight: .bold)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Spaced uppercase caption, e.g. "POWER", "COLLECTION".
struct Caption: View {
    let text: String
    var color: Color? = nil
    var size: CGFloat = 9
    var spacing: CGFloat = 2.6

    init(_ text: String, color: Color? = nil, size: CGFloat = 9, spacing: CGFloat = 2.6) {
        self.text = text; self.color = color; self.size = size; self.spacing = spacing
    }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: size, weight: .bold))
            .tracking(spacing)
            .foregroundStyle(color ?? Theme.textMuted)
    }
}

/// Black background with a soft glow of the accent colour from the top.
struct VelourBackground: View {
    var body: some View {
        ZStack {
            Theme.background
            // A faint wash of the accent at the top — barely there, like light on lacquer.
            RadialGradient(colors: [Theme.accent.opacity(0.07), .clear],
                           center: UnitPoint(x: 0.5, y: -0.15), startRadius: 0, endRadius: 480)
        }
        .ignoresSafeArea()
    }
}

/// Section header: "COLLECTION ───────"
struct SectionHeader: View {
    let title: String
    var body: some View {
        HStack(spacing: 12) {
            Caption(title, color: Theme.accent, size: 10.5, spacing: 3.5)
            LinearGradient(colors: [Theme.hairline, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
        }
    }
}

/// "REMOTE CONTROL FOR SMART TV" + "The Remote" header.
struct ScreenHeader<Trailing: View>: View {
    let number: Int
    let plain: String
    let italic: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Caption(Brand.eyebrow, color: Theme.accent, size: 10, spacing: 2.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                // "The" in white, the key word in the accent colour — bold and confident.
                (Text(plain + " ").foregroundStyle(Theme.text) + Text(italic).foregroundStyle(Theme.accent))
                    .font(.system(size: 34, weight: .heavy, design: .default))
                    .tracking(-0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer()
            HStack(spacing: 10) { trailing }
        }
        .padding(.horizontal, 26)
        .padding(.top, 8)
    }
}
