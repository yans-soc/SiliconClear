import SiliconClearCore
import SwiftUI

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    var isLightColor: Bool {
        let nsColor = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.black
        let lum = 0.2126 * nsColor.redComponent + 0.7152 * nsColor.greenComponent + 0.0722 * nsColor.blueComponent
        return lum > 0.58
    }

    /// Blends two sRGB colors cleanly without losing color space fidelity.
    func blended(with other: Color, fraction: CGFloat) -> Color {
        let f = min(1, max(0, fraction))
        let c1 = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let c2 = NSColor(other).usingColorSpace(.sRGB) ?? .black
        let r = c1.redComponent * (1 - f) + c2.redComponent * f
        let g = c1.greenComponent * (1 - f) + c2.greenComponent * f
        let b = c1.blueComponent * (1 - f) + c2.blueComponent * f
        return Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    var srgbNSColor: NSColor {
        NSColor(self).usingColorSpace(.sRGB) ?? .black
    }
}

struct ThemePalette {
    let theme: AppTheme

    var primary: Color { Color(hex: theme.primaryHex) }
    var secondary: Color { Color(hex: theme.secondaryHex) }
    var accent: Color { Color(hex: theme.accentHex) }

    var swatchGradient: LinearGradient {
        LinearGradient(
            colors: [primary, secondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var auraBackground: LinearGradient {
        LinearGradient(
            colors: [primary.opacity(0.45), secondary.opacity(0.30)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var overlayBackground: LinearGradient {
        LinearGradient(
            colors: [primary.opacity(0.55), secondary.opacity(0.40)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var borderGradient: LinearGradient {
        LinearGradient(
            colors: [accent.opacity(0.65), secondary.opacity(0.35)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
