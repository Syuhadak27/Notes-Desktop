import SwiftUI
import AppKit

/* ============================================================
   Design system — values from the Android reference Theme.kt
   ============================================================ */

func parseHex(_ hex: String) -> Color {
    let clean = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    func from(_ full: String) -> Color? {
        guard full.count == 6, let value = Int(full, radix: 16) else { return nil }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
    switch clean.count {
    case 6: return from(clean) ?? Color(red: 0.36, green: 0.49, blue: 0.98)
    case 8: return from(String(clean.prefix(6))) ?? Color(red: 0.36, green: 0.49, blue: 0.98)
    case 3:
        let full = clean.map { "\($0)\($0)" }.joined()
        return from(full) ?? Color(red: 0.36, green: 0.49, blue: 0.98)
    default: return Color(red: 0.36, green: 0.49, blue: 0.98)
    }
}

func nsColor(_ hex: String) -> NSColor {
    let (r, g, b) = hexToRgb(hex)
    return NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255,
                   blue: CGFloat(b) / 255, alpha: 1)
}

func rgba(_ hex: String, _ alpha: Double) -> Color {
    parseHex(hex).opacity(alpha)
}

/// Colors of the app (light & dark), mirroring CatatanColors in Android.
struct CatatanColors {
    var isDark: Bool
    var bg: Color
    var bgElevated: Color
    var surface: Color
    var surface2: Color
    var surface3: Color
    var sidebar: Color
    var text: Color
    var text2: Color
    var text3: Color
    var border: Color
    var borderStrong: Color
    var danger: Color
    var dangerSoft: Color
    var warn: Color
    var success: Color
    var accent: Color
    var accentStrong: Color
    var accentSoft: Color
    var accentSofter: Color
    var accentFg: Color
    var scrim: Color
}

func lightColors(_ accentHex: String) -> CatatanColors {
    CatatanColors(
        isDark: false,
        bg: parseHex("#F3F4F8"),
        bgElevated: parseHex("#FFFFFF"),
        surface: parseHex("#FFFFFF"),
        surface2: parseHex("#F4F5F8"),
        surface3: parseHex("#E9EBF1"),
        sidebar: parseHex("#EEF0F5"),
        text: parseHex("#1B1C20"),
        text2: parseHex("#5F626D"),
        text3: parseHex("#8B8E99"),
        border: parseHex("#232630").opacity(0.09),
        borderStrong: parseHex("#232630").opacity(0.16),
        danger: parseHex("#E5484D"),
        dangerSoft: parseHex("#E5484D").opacity(0.12),
        warn: parseHex("#C2820A"),
        success: parseHex("#1A9B63"),
        accent: parseHex(accentHex),
        accentStrong: parseHex(darkenHex(accentHex, percent: 10)),
        accentSoft: rgba(accentHex, 0.14),
        accentSofter: rgba(accentHex, 0.07),
        accentFg: parseHex(contrastColor(accentHex)),
        scrim: parseHex("#0C0E14").opacity(0.48)
    )
}

func darkColors(_ accentHex: String) -> CatatanColors {
    CatatanColors(
        isDark: true,
        bg: parseHex("#0E1015"),
        bgElevated: parseHex("#161920"),
        surface: parseHex("#191C24"),
        surface2: parseHex("#222630"),
        surface3: parseHex("#2C313D"),
        sidebar: parseHex("#12151B"),
        text: parseHex("#F0F2F7"),
        text2: parseHex("#A6AAB6"),
        text3: parseHex("#757B89"),
        border: parseHex("#FFFFFF").opacity(0.08),
        borderStrong: parseHex("#FFFFFF").opacity(0.15),
        danger: parseHex("#FF6369"),
        dangerSoft: parseHex("#FF6369").opacity(0.14),
        warn: parseHex("#F5B544"),
        success: parseHex("#3DD68C"),
        accent: parseHex(accentHex),
        accentStrong: parseHex(accentHex),
        accentSoft: rgba(accentHex, 0.14),
        accentSofter: rgba(accentHex, 0.07),
        accentFg: parseHex(contrastColor(accentHex)),
        scrim: Color.black.opacity(0.48)
    )
}

/// Standard accent presets (same as the Android/web ACCENTS).
let accentColors = [
    "#5b7cfa", "#8b5cf6", "#ec4899", "#ef4444",
    "#f59e0b", "#10b981", "#06b6d4", "#64748b"
]

struct CatatanTheme {
    // Standard radii
    static let rSm: CGFloat = 10
    static let r: CGFloat = 14
    static let rLg: CGFloat = 20
    static let rBtn: CGFloat = 11
    static let rSheet: CGFloat = 22
    static let rFab: CGFloat = 18
    static let rToolbar: CGFloat = 15
    static let rToast: CGFloat = 11
}

/// Font according to the editor setting: sans | serif | mono
func editorFont(_ name: String?, size: CGFloat) -> Font {
    switch name {
    case "serif": return .system(size: size, design: .serif)
    case "mono": return .system(size: size, design: .monospaced)
    default: return .system(size: size)
    }
}

/// Paper background: blank | lines | grid | dots
struct PaperBackground: View {
    var paper: String
    var tint: Color

    var body: some View {
        Canvas { context, size in
            if paper == "blank" { return }
            let step: CGFloat = 28
            switch paper {
            case "lines":
                var y = step
                while y < size.height {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(path, with: .color(tint), lineWidth: 1)
                    y += step
                }
            case "grid":
                var x = step
                while x < size.width {
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(path, with: .color(tint), lineWidth: 1)
                    x += step
                }
                var y = step
                while y < size.height {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(path, with: .color(tint), lineWidth: 1)
                    y += step
                }
            case "dots":
                var x = step
                while x < size.width {
                    var y = step
                    while y < size.height {
                        context.fill(Path(ellipseIn: CGRect(x: x - 1.4, y: y - 1.4, width: 2.8, height: 2.8)),
                                     with: .color(tint))
                        y += step
                    }
                    x += step
                }
            default: break
            }
        }
        .allowsHitTesting(false)
    }
}

/// Environment key with the active colors.
private struct CatatanColorsKey: EnvironmentKey {
    static let defaultValue = lightColors("#5b7cfa")
}

extension EnvironmentValues {
    var catatan: CatatanColors {
        get { self[CatatanColorsKey.self] }
        set { self[CatatanColorsKey.self] = newValue }
    }
}

/// Reads settings and provides colors + appearance.
struct ThemeProvider<Content: View>: View {
    var theme: String
    var accent: String
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: () -> Content

    private var isDark: Bool {
        switch theme {
        case "dark": return true
        case "light": return false
        default: return scheme == .dark
        }
    }

    var body: some View {
        let colors = isDark ? darkColors(accent) : lightColors(accent)
        content()
            .environment(\.catatan, colors)
            .preferredColorScheme(theme == "system" ? nil : (isDark ? .dark : .light))
    }
}
