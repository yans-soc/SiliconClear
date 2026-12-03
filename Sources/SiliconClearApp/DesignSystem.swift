import AppKit
import SiliconClearCore
import SwiftUI

// MARK: - Native AppKit Visual Effect Bridge (retained for subtle macOS material where appropriate)

struct VisualEffectGlass: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

// MARK: - Design Tokens: Semantic Colors (Extracted 1:1 from HTML Reference)

struct SCSemanticColors: Sendable {
    let mode: AppAppearanceMode

    // Surfaces
    let shell: Color
    let sidebar: Color
    let card: Color
    let cardElevated: Color
    let border: Color

    // Text
    let textPrimary: Color
    let textMuted: Color

    // Focal Hero Surface (white in Dark Mode, ink-black in Light Mode)
    let heroSurface: Color
    let onHeroSurface: Color
    let heroMuted: Color

    // Brand & Chart
    let accentBlue: Color
    let onAccentBlue: Color
    let chartBlue: Color

    // Signature Pastel Card Headers & Memory Segments (invariant across modes)
    let pastelBlue: Color
    let onPastelBlue: Color
    let pastelPeach: Color
    let onPastelPeach: Color
    let pastelYellow: Color
    let onPastelYellow: Color
    let pastelMint: Color
    let onPastelMint: Color

    // Status Pills
    let positiveBg: Color
    let onPositiveBg: Color
    let warningBg: Color
    let onWarningBg: Color
    let negativeBg: Color
    let onNegativeBg: Color
    let heroSafeBg: Color
    let onHeroSafeBg: Color

    // Shadow
    let cardShadow: Color

    // AppKit NSColor for zero-white-flash window backgrounds
    var shellNSColor: NSColor {
        shell.srgbNSColor
    }

    static let dark = SCSemanticColors.forMode(.dark, theme: .cyberNavy)
    static let light = SCSemanticColors.forMode(.light, theme: .cyberNavy)

    /// Resolves semantic colors for the active Dark/Light appearance AND selected 10-preset accent theme.
    /// Keeps surface hierarchy crisp, status pills invariant, and contrast WCAG-legible in both modes.
    static func forMode(_ mode: AppAppearanceMode, theme: AppTheme = .cyberNavy) -> SCSemanticColors {
        let palette = ThemePalette(theme: theme)
        let themePrimary = palette.primary
        let themeAccent = palette.accent

        if mode == .dark {
            // Subtle theme atmosphere blended into dark Bento shells without sacrificing readability
            let shell = Color(hex: "#0F1014").blended(with: themePrimary, fraction: 0.14)
            let sidebar = Color(hex: "#131419").blended(with: themePrimary, fraction: 0.18)
            let card = Color(hex: "#18191F").blended(with: themePrimary, fraction: 0.10)
            let cardElevated = Color(hex: "#21232C").blended(with: themeAccent, fraction: 0.10)
            let border = Color(hex: "#262832").blended(with: themeAccent, fraction: 0.22)
            let onAccent = themeAccent.isLightColor ? Color(hex: "#111217") : Color(hex: "#FFFFFF")
            let chartColor = themeAccent.blended(with: Color.white, fraction: 0.12)

            return SCSemanticColors(
                mode: .dark,
                shell: shell,
                sidebar: sidebar,
                card: card,
                cardElevated: cardElevated,
                border: border,
                textPrimary: Color(hex: "#F4F4F6"),
                textMuted: Color(hex: "#9CA3AF"),
                heroSurface: Color(hex: "#FFFFFF"),
                onHeroSurface: Color(hex: "#111217"),
                heroMuted: Color(hex: "#52525B"),
                accentBlue: themeAccent,
                onAccentBlue: onAccent,
                chartBlue: chartColor,
                pastelBlue: Color(hex: "#7BA0FF"),
                onPastelBlue: Color(hex: "#0F172A"),
                pastelPeach: Color(hex: "#F59E7A"),
                onPastelPeach: Color(hex: "#1C100B"),
                pastelYellow: Color(hex: "#FDE073"),
                onPastelYellow: Color(hex: "#1C1908"),
                pastelMint: Color(hex: "#6EE7A0"),
                onPastelMint: Color(hex: "#091E12"),
                positiveBg: Color(hex: "#143325"),
                onPositiveBg: Color(hex: "#6EE7A0"),
                warningBg: Color(hex: "#38191E"),
                onWarningBg: Color(hex: "#FDA4AF"),
                negativeBg: Color(hex: "#38191E"),
                onNegativeBg: Color(hex: "#FDA4AF"),
                heroSafeBg: Color(hex: "#DCFCE7"),
                onHeroSafeBg: Color(hex: "#14532D"),
                cardShadow: Color.black.opacity(0.28)
            )
        } else {
            // Light Mode: crisp white cards on gently theme-tinted canvas & sidebar,
            // with darkened high-contrast accent for pale pastel presets so buttons/links stay legible.
            let lightAccent = themeAccent.isLightColor
                ? themeAccent.blended(with: themePrimary.isLightColor ? Color(hex: "#1C1B23") : themePrimary, fraction: 0.45)
                : themeAccent
            let onAccent = lightAccent.isLightColor ? Color(hex: "#111217") : Color(hex: "#FFFFFF")
            let shell = Color(hex: "#FDF8FF").blended(with: lightAccent, fraction: 0.06)
            let sidebar = Color(hex: "#F7F1FD").blended(with: lightAccent, fraction: 0.10)
            let card = Color(hex: "#FFFFFF")
            let cardElevated = Color(hex: "#F1ECF8").blended(with: lightAccent, fraction: 0.08)
            let border = Color(hex: "#C9C4D6").blended(with: lightAccent, fraction: 0.22)
            let heroSurface = Color(hex: "#18181B").blended(with: themePrimary.isLightColor ? lightAccent : themePrimary, fraction: 0.22)

            return SCSemanticColors(
                mode: .light,
                shell: shell,
                sidebar: sidebar,
                card: card,
                cardElevated: cardElevated,
                border: border,
                textPrimary: Color(hex: "#1C1B23"),
                textMuted: Color(hex: "#474554"),
                heroSurface: heroSurface,
                onHeroSurface: Color(hex: "#FFFFFF"),
                heroMuted: Color(hex: "#D4D4D8"),
                accentBlue: lightAccent,
                onAccentBlue: onAccent,
                chartBlue: lightAccent,
                pastelBlue: Color(hex: "#7BA0FF"),
                onPastelBlue: Color(hex: "#0F172A"),
                pastelPeach: Color(hex: "#F59E7A"),
                onPastelPeach: Color(hex: "#1C100B"),
                pastelYellow: Color(hex: "#FDE073"),
                onPastelYellow: Color(hex: "#1C1908"),
                pastelMint: Color(hex: "#6EE7A0"),
                onPastelMint: Color(hex: "#091E12"),
                positiveBg: Color(hex: "#DCFCE7"),
                onPositiveBg: Color(hex: "#14532D"),
                warningBg: Color(hex: "#FFEDD5"),
                onWarningBg: Color(hex: "#7C2D12"),
                negativeBg: Color(hex: "#FEE2E2"),
                onNegativeBg: Color(hex: "#7F1D1D"),
                heroSafeBg: Color(hex: "#143325"),
                onHeroSafeBg: Color(hex: "#6EE7A0"),
                cardShadow: Color.black.opacity(0.06)
            )
        }
    }
}

private struct SCColorsEnvironmentKey: EnvironmentKey {
    static let defaultValue: SCSemanticColors = .dark
}

extension EnvironmentValues {
    var scColors: SCSemanticColors {
        get { self[SCColorsEnvironmentKey.self] }
        set { self[SCColorsEnvironmentKey.self] = newValue }
    }
}

// MARK: - Design Tokens: Typography (Extracted from HTML Tailwind Config)

enum SCTypography {
    static let displayLg = Font.system(size: 36, weight: .bold)
    static let headlineLg = Font.system(size: 26, weight: .semibold)
    static let headlineMd = Font.system(size: 20, weight: .semibold)
    static let titleMd = Font.system(size: 16, weight: .semibold)
    static let bodyMd = Font.system(size: 14, weight: .regular)
    static let bodySm = Font.system(size: 13, weight: .regular)
    static let labelLg = Font.system(size: 14, weight: .semibold)
    static let labelSm = Font.system(size: 12, weight: .medium)
    static let monoSm = Font.system(size: 12, weight: .regular, design: .monospaced)
}

// MARK: - Design Tokens: Spacing, Radius & Motion

enum SCSpacing {
    static let gutterXs: CGFloat = 4
    static let gutterSm: CGFloat = 8
    static let gutterMd: CGFloat = 16
    static let gutterLg: CGFloat = 24
    static let gutterXl: CGFloat = 32
    static let section: CGFloat = 40
    static let pageMargin: CGFloat = 24
}

enum SCRadius {
    static let sm: CGFloat = 6
    static let regular: CGFloat = 10
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
    static let full: CGFloat = 9999
}

enum SCMotion {
    static let stateChange = Animation.easeOut(duration: 0.12)
    static let surfaceEnter = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.22)
    static let surfaceExit = Animation.timingCurve(0.3, 0, 1, 1, duration: 0.15)
}

// MARK: - Pill & Circular Button Styles

enum SCButtonVariant {
    case heroPrimary
    case accent(Color)
    case secondary
    case danger
}

struct SCButtonStyle: ButtonStyle {
    let variant: SCButtonVariant
    var compact: Bool = false

    @Environment(\.scColors) private var colors
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(SCTypography.labelSm)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 6 : 8)
            .background(backgroundColor(isPressed: configuration.isPressed), in: Capsule())
            .foregroundStyle(foregroundColor)
            .overlay(
                Capsule()
                    .strokeBorder(borderColor, lineWidth: needsBorder ? 1 : 0)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : (isHovered ? 0.92 : 1.0)) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(SCMotion.stateChange, value: isHovered)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }

    private var needsBorder: Bool {
        if case .secondary = variant { return true }
        return false
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        switch variant {
        case .heroPrimary:
            return colors.heroSurface
        case .accent(let accent):
            return accent
        case .secondary:
            return isHovered ? colors.border : colors.cardElevated
        case .danger:
            return colors.negativeBg
        }
    }

    private var foregroundColor: Color {
        switch variant {
        case .heroPrimary:
            return colors.onHeroSurface
        case .accent(let accent):
            return accent.isLightColor ? Color(hex: "#111217") : Color(hex: "#FFFFFF")
        case .secondary:
            return colors.textPrimary
        case .danger:
            return colors.onNegativeBg
        }
    }

    private var borderColor: Color {
        switch variant {
        case .secondary:
            return colors.border
        default:
            return .clear
        }
    }
}

struct SCCircularIconButtonStyle: ButtonStyle {
    var size: CGFloat = 36
    var fill: Color? = nil
    var foreground: Color? = nil
    var bordered: Bool = true

    @Environment(\.scColors) private var colors
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: size, height: size)
            .background(
                Circle().fill(fill ?? (isHovered ? colors.cardElevated : colors.card))
            )
            .foregroundStyle(foreground ?? (isHovered ? colors.textPrimary : colors.textMuted))
            .overlay(
                Circle().strokeBorder(bordered ? colors.border : Color.clear, lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1.0) : 0.45)
            .animation(SCMotion.stateChange, value: isHovered)
            .onHover { isHovered = $0 }
    }
}

// MARK: - Reusable Bento Card Surfaces

struct BentoCard<Content: View>: View {
    var padding: CGFloat = SCSpacing.gutterMd
    var cornerRadius: CGFloat = SCRadius.xl
    var isInset: Bool = false
    var stretchVertically: Bool = false
    @ViewBuilder let content: () -> Content

    @Environment(\.scColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: SCSpacing.gutterMd) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, maxHeight: stretchVertically ? .infinity : nil, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(isInset ? colors.sidebar : colors.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(colors.border, lineWidth: 1)
        )
    }
}

struct PastelStatusCard: View {
    let title: String
    let value: String
    let badgeText: String
    let badgeKind: StatusPillKind
    let subtitle: String
    let headerColor: Color
    let onHeaderColor: Color

    @Environment(\.scColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(SCTypography.labelLg)
                    .foregroundStyle(onHeaderColor)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SCSpacing.gutterMd)
            .padding(.vertical, SCSpacing.gutterSm)
            .background(headerColor)

            VStack(alignment: .leading, spacing: SCSpacing.gutterXs) {
                HStack(spacing: SCSpacing.gutterSm) {
                    Text(value)
                        .font(SCTypography.headlineLg)
                        .tracking(-0.4)
                        .monospacedDigit()
                        .foregroundStyle(colors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    StatusPill(text: badgeText, kind: badgeKind)
                }
                Text(subtitle)
                    .font(SCTypography.labelSm)
                    .monospacedDigit()
                    .foregroundStyle(colors.textMuted)
                    .lineLimit(1)
            }
            .padding(SCSpacing.gutterMd)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(colors.card)
        .clipShape(RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous)
                .strokeBorder(colors.border, lineWidth: 1)
        )
    }
}

struct HeroFocalCard<Trailing: View>: View {
    let label: String
    let value: String
    let badgeText: String
    let subtitle: String
    @ViewBuilder let trailing: () -> Trailing

    @Environment(\.scColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: SCSpacing.gutterMd) {
            HStack(spacing: SCSpacing.gutterSm) {
                Text(label)
                    .font(SCTypography.bodySm)
                    .foregroundStyle(colors.heroMuted)
                    .lineLimit(1)
                Spacer()
                trailing()
            }

            HStack(spacing: SCSpacing.gutterSm) {
                Text(value)
                    .font(SCTypography.headlineLg)
                    .tracking(-0.4)
                    .monospacedDigit()
                    .foregroundStyle(colors.onHeroSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(badgeText)
                    .font(SCTypography.labelSm)
                    .padding(.horizontal, SCSpacing.gutterSm)
                    .padding(.vertical, 3)
                    .background(colors.heroSafeBg, in: Capsule())
                    .foregroundStyle(colors.onHeroSafeBg)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Text(subtitle)
                .font(SCTypography.labelSm)
                .foregroundStyle(colors.heroMuted)
                .lineLimit(2)
        }
        .padding(SCSpacing.gutterMd)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(colors.heroSurface, in: RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous)
                .strokeBorder(colors.mode == .light ? Color.clear : Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

enum StatusPillKind {
    case positive
    case warning
    case negative
    case neutral
}

struct StatusPill: View {
    let text: String
    let kind: StatusPillKind
    var dotColor: Color? = nil

    @Environment(\.scColors) private var colors

    private var bg: Color {
        switch kind {
        case .positive: return colors.positiveBg
        case .warning: return colors.warningBg
        case .negative: return colors.negativeBg
        case .neutral: return colors.cardElevated
        }
    }

    private var fg: Color {
        switch kind {
        case .positive: return colors.onPositiveBg
        case .warning: return colors.onWarningBg
        case .negative: return colors.onNegativeBg
        case .neutral: return colors.textMuted
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(SCTypography.labelSm)
                .monospacedDigit()
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, SCSpacing.gutterSm)
        .padding(.vertical, 3)
        .background(bg, in: Capsule())
        .foregroundStyle(fg)
    }
}
