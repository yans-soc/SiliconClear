import SiliconClearCore
import SwiftUI

// MARK: - Memory Pressure & Safety Tier Pills

struct MemoryPressureBadge: View {
    let level: MemoryPressureLevel
    var showDot: Bool = false

    @Environment(\.scColors) private var colors

    private var kind: StatusPillKind {
        switch level {
        case .normal: return .positive
        case .warning: return .warning
        case .critical: return .negative
        case .unknown: return .neutral
        }
    }

    private var dot: Color? {
        guard showDot else { return nil }
        switch level {
        case .normal: return colors.pastelMint
        case .warning: return colors.pastelPeach
        case .critical: return colors.onNegativeBg
        case .unknown: return colors.textMuted
        }
    }

    var body: some View {
        StatusPill(text: level.label, kind: kind, dotColor: dot)
            .accessibilityLabel("Memory Pressure \(level.label)")
    }
}

struct SafetyTierBadge: View {
    let tier: SafetyTier

    private var kind: StatusPillKind {
        switch tier {
        case .safe: return .positive
        case .caution: return .warning
        case .review: return .neutral
        }
    }

    private var title: String {
        switch tier {
        case .safe: return "Safe"
        case .caution: return "Active App"
        case .review: return "Review"
        }
    }

    var body: some View {
        StatusPill(text: title, kind: kind)
            .accessibilityLabel("Safety tier: \(title)")
    }
}

// MARK: - 4-Segment Pastel Memory Bar (Exact HTML Reference)

struct SegmentedMemoryBar: View {
    let snapshot: MemorySnapshot

    @Environment(\.scColors) private var colors

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 2
            let w = max(0, geo.size.width - gap * 3)
            let fractions = snapshot.barSegmentFractions
            let activeW = w * fractions[0]
            let wiredW = w * fractions[1]
            let compressedW = w * fractions[2]
            let purgeableW = w * fractions[3]

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(colors.cardElevated)
                HStack(spacing: gap) {
                    Rectangle().fill(colors.pastelBlue).frame(width: max(0, activeW))
                    Rectangle().fill(colors.pastelPeach).frame(width: max(0, wiredW))
                    Rectangle().fill(colors.pastelYellow).frame(width: max(0, compressedW))
                    Rectangle().fill(colors.pastelMint).frame(width: max(0, purgeableW))
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 10)
        .accessibilityLabel("Memory allocation: \(snapshot.memoryUsedPercent)% used")
    }
}

// MARK: - Live Periwinkle Pressure Timeline Bar Chart (ram_pressure/code.html)

struct PressureTimelineChart: View {
    let samples: [Int]
    let onOpenOverlay: () -> Void

    @Environment(\.scColors) private var colors

    private let labels = ["60m", "50m", "40m", "30m", "20m", "10m", "5m", "Now"]

    private var paddedSamples: [Int] {
        if samples.isEmpty {
            return Array(repeating: 0, count: 8)
        }
        if samples.count >= 8 {
            return Array(samples.suffix(8))
        }
        let first = samples.first ?? 0
        return Array(repeating: first, count: 8 - samples.count) + samples
    }

    var body: some View {
        BentoCard {
            HStack(alignment: .top, spacing: SCSpacing.gutterSm) {
                HStack(alignment: .firstTextBaseline, spacing: SCSpacing.gutterSm) {
                    Text("Pressure Timeline")
                        .font(SCTypography.titleMd)
                        .foregroundStyle(colors.textPrimary)
                    Text("Live rolling samples")
                        .font(SCTypography.labelSm)
                        .foregroundStyle(colors.textMuted)
                }
                Spacer()
                Button(action: onOpenOverlay) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(
                    SCCircularIconButtonStyle(
                        size: 36,
                        fill: colors.heroSurface,
                        foreground: colors.onHeroSurface,
                        bordered: false
                    )
                )
                .help("Open Floating Status Overlay")
                .accessibilityLabel("Open floating overlay")
            }

            let values = paddedSamples
            HStack(alignment: .bottom, spacing: SCSpacing.gutterSm) {
                VStack(alignment: .trailing) {
                    Text("100%").lineLimit(1)
                    Spacer()
                    Text("50%").lineLimit(1)
                    Spacer()
                    Text("0%").lineLimit(1)
                }
                .font(SCTypography.labelSm)
                .monospacedDigit()
                .foregroundStyle(colors.textMuted)
                .frame(width: 40, height: 144)

                GeometryReader { geo in
                    let chartHeight = max(40, geo.size.height - 24)
                    HStack(alignment: .bottom, spacing: SCSpacing.gutterSm) {
                        ForEach(0..<8, id: \.self) { index in
                            let pct = min(100, max(4, values[index]))
                            let isNow = index == 7
                            VStack(spacing: 4) {
                                Spacer(minLength: 0)
                                if isNow {
                                    Text("\(values[index])%")
                                        .font(SCTypography.labelSm)
                                        .monospacedDigit()
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(colors.cardElevated, in: RoundedRectangle(cornerRadius: SCRadius.sm, style: .continuous))
                                        .foregroundStyle(colors.textPrimary)
                                }
                                UnevenRoundedRectangle(
                                    topLeadingRadius: SCRadius.md,
                                    bottomLeadingRadius: 2,
                                    bottomTrailingRadius: 2,
                                    topTrailingRadius: SCRadius.md,
                                    style: .continuous
                                )
                                .fill(colors.chartBlue)
                                .frame(height: max(8, chartHeight * (CGFloat(pct) / 100.0)))
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.bottom, SCSpacing.gutterXs)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(colors.border)
                            .frame(height: 1)
                    }
                }
                .frame(height: 144)
            }

            HStack(spacing: SCSpacing.gutterSm) {
                Spacer().frame(width: 40)
                ForEach(0..<8, id: \.self) { idx in
                    Text(labels[idx])
                        .font(SCTypography.labelSm)
                        .foregroundStyle(idx == 7 ? colors.textPrimary : colors.textMuted)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Top Utility Bar (Shared Across Dashboard Pages)

struct BentoTopUtilityBar: View {
    @Binding var searchText: String
    let searchPlaceholder: String
    let specSummary: String
    let accentColor: Color
    let appearanceMode: AppAppearanceMode
    let onToggleAppearance: () -> Void

    @Environment(\.scColors) private var colors

    var body: some View {
        HStack(spacing: SCSpacing.gutterMd) {
            // Pill Search Input
            HStack(spacing: SCSpacing.gutterSm) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(colors.textMuted)
                TextField(searchPlaceholder, text: $searchText)
                    .textFieldStyle(.plain)
                    .font(SCTypography.bodySm)
                    .foregroundStyle(colors.textPrimary)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(colors.textMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: 320)
            .background(colors.card, in: Capsule())
            .overlay(Capsule().strokeBorder(colors.border, lineWidth: 1))

            Text(specSummary)
                .font(SCTypography.labelSm)
                .foregroundStyle(colors.textMuted)
                .lineLimit(1)

            Spacer(minLength: SCSpacing.gutterSm)

            HStack(spacing: SCSpacing.gutterSm) {
                Button(action: onToggleAppearance) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: appearanceMode == .dark ? "sun.max" : "moon")
                            .font(.system(size: 15, weight: .medium))
                        Circle()
                            .fill(colors.pastelMint)
                            .frame(width: 7, height: 7)
                            .offset(x: 4, y: -3)
                    }
                }
                .buttonStyle(SCCircularIconButtonStyle(size: 40))
                .help(appearanceMode == .dark ? "Switch to Light Mode" : "Switch to Dark Mode")
                .accessibilityLabel("Toggle Dark or Light Mode")

                Text("SC")
                    .font(SCTypography.labelSm)
                    .foregroundStyle(accentColor.isLightColor ? Color(hex: "#111217") : Color.white)
                    .frame(width: 40, height: 40)
                    .background(accentColor, in: Circle())
                    .accessibilityLabel("SiliconClear")
            }
        }
    }
}
