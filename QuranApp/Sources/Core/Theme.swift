import SwiftUI

// MARK: - Hex colours

extension Color {
    /// `Color(hex: 0x276F54)` — sRGB, opaque.
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

// MARK: - Reading palettes (spec 01 §14.1)

struct ReadingPalette: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let paperHex: UInt32
    let inkHex: UInt32
    let dark: Bool
    let tintsChrome: Bool

    var paper: Color { Color(hex: paperHex) }
    var ink: Color { Color(hex: inkHex) }

    static let light = ReadingPalette(id: "light", label: "فاتح", paperHex: 0xFFFFFF, inkHex: 0x20251F, dark: false, tintsChrome: false)
    static let sepia = ReadingPalette(id: "sepia", label: "ورقي", paperHex: 0xF2E4C9, inkHex: 0x3A2C18, dark: false, tintsChrome: true)
    static let mint = ReadingPalette(id: "mint", label: "أخضر هادئ", paperHex: 0xE4EEE2, inkHex: 0x1E2E22, dark: false, tintsChrome: true)
    static let dark = ReadingPalette(id: "dark", label: "ليلي", paperHex: 0x000000, inkHex: 0xFFFFFF, dark: true, tintsChrome: false)
    static let brown = ReadingPalette(id: "brown", label: "بنّي داكن", paperHex: 0x241A10, inkHex: 0xE9DCC4, dark: true, tintsChrome: true)
    static let navy = ReadingPalette(id: "navy", label: "أزرق داكن", paperHex: 0x101B2B, inkHex: 0xD8E4F2, dark: true, tintsChrome: true)

    static let all: [ReadingPalette] = [.light, .sepia, .mint, .dark, .brown, .navy]

    static func byId(_ id: String) -> ReadingPalette {
        all.first { $0.id == id } ?? .light
    }

    /// Luminance remap used to recolour the (white paper / black ink) page scan on dark themes.
    /// Row per channel: [r, g, b, bias] on the 0…1 scale (spec 01 §14.2).
    var darkMatrix: [[Double]]? {
        guard dark else { return nil }
        let lo = 0.12, k = 1 / (1 - lo)
        let p = Self.components(paperHex), i = Self.components(inkHex)
        return (0..<3).map { c in
            let d = k * (p[c] - i[c])
            return [d * 0.299, d * 0.587, d * 0.114, i[c] - lo * d]
        }
    }

    static func components(_ hex: UInt32) -> [Double] {
        [Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255]
    }
}

// MARK: - App chrome colours (spec 01 §14.3–14.4)

struct AppColors: Sendable {
    var primary: Color
    var onPrimary: Color
    var primaryContainer: Color
    var onPrimaryContainer: Color
    var secondary: Color
    var background: Color
    var onBackground: Color
    var surface: Color
    var onSurface: Color
    var surfaceVariant: Color
    var onSurfaceVariant: Color
    var outline: Color
    var outlineVariant: Color
    var error: Color
    var errorContainer: Color
    var surfaceContainer: Color
    var surfaceContainerHigh: Color
    var inverseSurface: Color
    var inverseOnSurface: Color
    let isDark: Bool

    var quiet: Color { onSurface.opacity(0.68) }

    static func `for`(_ palette: ReadingPalette) -> AppColors {
        var c = palette.dark ? baseDark : baseLight
        guard palette.tintsChrome else { return c }
        let tint: (UInt32) -> Color = { hex in tintNeutral(hex, palette: palette) }
        let base = palette.dark ? BaseHex.dark : BaseHex.light
        c.background = tint(base.background)
        c.onBackground = tint(base.onSurface)
        c.surface = tint(base.surface)
        c.onSurface = tint(base.onSurface)
        c.surfaceVariant = tint(base.surfaceVariant)
        c.onSurfaceVariant = tint(base.onSurfaceVariant)
        c.outline = tint(base.outline)
        c.outlineVariant = tint(base.outlineVariant)
        c.surfaceContainer = tint(base.surfaceContainer)
        c.surfaceContainerHigh = tint(base.surfaceContainerHigh)
        c.inverseSurface = tint(base.inverseSurface)
        c.inverseOnSurface = tint(base.inverseOnSurface)
        return c
    }

    /// Maps a neutral colour onto the palette's paper↔ink ramp by its luminance.
    private static func tintNeutral(_ hex: UInt32, palette: ReadingPalette) -> Color {
        let c = ReadingPalette.components(hex)
        let l = 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
        let lo = ReadingPalette.components(palette.dark ? palette.paperHex : palette.inkHex)
        let hi = ReadingPalette.components(palette.dark ? palette.inkHex : palette.paperHex)
        let out = (0..<3).map { lo[$0] + l * (hi[$0] - lo[$0]) }
        return Color(.sRGB, red: out[0], green: out[1], blue: out[2])
    }

    private struct BaseHex {
        let background, surface, onSurface, surfaceVariant, onSurfaceVariant, outline, outlineVariant: UInt32
        let surfaceContainer, surfaceContainerHigh, inverseSurface, inverseOnSurface: UInt32
        static let light = BaseHex(background: 0xF8F4EA, surface: 0xFFFDF8, onSurface: 0x20251F, surfaceVariant: 0xEEF1E9,
                                   onSurfaceVariant: 0x677068, outline: 0x7D857E, outlineVariant: 0xDDD7CA,
                                   surfaceContainer: 0xF5F1E8, surfaceContainerHigh: 0xEFEAE1,
                                   inverseSurface: 0x2C312C, inverseOnSurface: 0xF1EEE6)
        static let dark = BaseHex(background: 0x111411, surface: 0x191D19, onSurface: 0xECE9DF, surfaceVariant: 0x202721,
                                  onSurfaceVariant: 0xAEB6AE, outline: 0x899188, outlineVariant: 0x323932,
                                  surfaceContainer: 0x191D19, surfaceContainerHigh: 0x222722,
                                  inverseSurface: 0xE3E8E1, inverseOnSurface: 0x252A25)
    }

    static let baseLight = AppColors(
        primary: Color(hex: 0x276F54), onPrimary: .white, primaryContainer: Color(hex: 0xDFECE4),
        onPrimaryContainer: Color(hex: 0x153D2D), secondary: Color(hex: 0xA47E36),
        background: Color(hex: 0xF8F4EA), onBackground: Color(hex: 0x20251F),
        surface: Color(hex: 0xFFFDF8), onSurface: Color(hex: 0x20251F),
        surfaceVariant: Color(hex: 0xEEF1E9), onSurfaceVariant: Color(hex: 0x677068),
        outline: Color(hex: 0x7D857E), outlineVariant: Color(hex: 0xDDD7CA),
        error: Color(hex: 0xA1443D), errorContainer: Color(hex: 0xF5DEDB),
        surfaceContainer: Color(hex: 0xF5F1E8), surfaceContainerHigh: Color(hex: 0xEFEAE1),
        inverseSurface: Color(hex: 0x2C312C), inverseOnSurface: Color(hex: 0xF1EEE6), isDark: false
    )

    static let baseDark = AppColors(
        primary: Color(hex: 0x79C5A0), onPrimary: Color(hex: 0x0C3525), primaryContainer: Color(hex: 0x1F4B38),
        onPrimaryContainer: Color(hex: 0xC6EED7), secondary: Color(hex: 0xD0AE66),
        background: Color(hex: 0x111411), onBackground: Color(hex: 0xECE9DF),
        surface: Color(hex: 0x191D19), onSurface: Color(hex: 0xECE9DF),
        surfaceVariant: Color(hex: 0x202721), onSurfaceVariant: Color(hex: 0xAEB6AE),
        outline: Color(hex: 0x899188), outlineVariant: Color(hex: 0x323932),
        error: Color(hex: 0xE58C84), errorContainer: Color(hex: 0x752620),
        surfaceContainer: Color(hex: 0x191D19), surfaceContainerHigh: Color(hex: 0x222722),
        inverseSurface: Color(hex: 0xE3E8E1), inverseOnSurface: Color(hex: 0x252A25), isDark: true
    )
}

// MARK: - Functional colours (identical in every theme)

enum Brand {
    static let bookmarkGold = Color(hex: 0xD4A017)
    static let bookmarkViolet = Color(hex: 0x7E57C2)
    static let bookmarkRed = Color(hex: 0xC62828)
    static let bookmarkTeal = Color(hex: 0x00A3B4)
    static let note = Color(hex: 0x8D6E63)
    static let ayahSelection = Color(hex: 0x276F54)
    static let statusRed = Color(hex: 0xE53935)
    static let statusGreen = Color(hex: 0x2E9E45)
    static let statusGold = Color(hex: 0xC28A16)
    static let statusBlue = Color(hex: 0x2F6FE4)
    static let searchFlash = Color(hex: 0xF4511E)

    static let bookmarkSlots: [Color] = [bookmarkGold, bookmarkViolet, bookmarkRed, bookmarkTeal]

    /// `headerStatusColor`: a colour id from settings, or the caller's muted colour.
    static func status(_ id: String, muted: Color) -> Color {
        switch id {
        case "red": statusRed
        case "green": statusGreen
        case "gold": statusGold
        case "blue": statusBlue
        default: muted
        }
    }
}

// MARK: - Environment

private struct AppColorsKey: EnvironmentKey {
    static let defaultValue = AppColors.baseLight
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = ReadingPalette.light
}

extension EnvironmentValues {
    var appColors: AppColors {
        get { self[AppColorsKey.self] }
        set { self[AppColorsKey.self] = newValue }
    }

    var palette: ReadingPalette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

// MARK: - Typography (spec 01 §15)

enum AppFont {
    enum Weight { case regular, medium, semibold, bold }

    static func ui(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        let name = switch weight {
        case .regular: "IBMPlexSansArabic"
        case .medium: "IBMPlexSansArabic-Medm"
        case .semibold: "IBMPlexSansArabic-SmBld"
        case .bold: "IBMPlexSansArabic-Bold"
        }
        return .custom(name, size: size)
    }

    static func reading(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "NotoNaskhArabic-Bold" : "NotoNaskhArabic-Regular", size: size)
    }

    // Material 3 roles used across the app.
    static let titleLarge = ui(22)
    static let titleMedium = ui(16, .medium)
    static let titleSmall = ui(14, .medium)
    static let bodyLarge = ui(16)
    static let bodyMedium = ui(14)
    static let bodySmall = ui(12)
    static let labelLarge = ui(14, .medium)
    static let labelMedium = ui(12, .medium)
    static let labelSmall = ui(11, .medium)
    static let headlineSmall = ui(24)
}
