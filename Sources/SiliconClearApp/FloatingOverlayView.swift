import SiliconClearCore
import SwiftUI

struct FloatingOverlayView: View {
    @Bindable var state: AppState
    var onRestoreDashboard: () -> Void
    var onHideOverlay: () -> Void

    @Environment(\.scColors) private var colors

    private var statusDotColor: Color {
        switch state.memorySnapshot.pressureLevel {
        case .normal: return colors.pastelMint
        case .warning: return colors.pastelPeach
        case .critical: return colors.onNegativeBg
        case .unknown: return colors.textMuted
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SCSpacing.gutterSm) {
            // Top Header (floating_status_overlay/code.html)
            HStack(spacing: SCSpacing.gutterSm) {
                HStack(spacing: SCSpacing.gutterSm) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 10, height: 10)
                    Text("SiliconClear")
                        .font(SCTypography.titleMd)
                        .tracking(-0.1)
                        .foregroundStyle(colors.textPrimary)
                    MemoryPressureBadge(level: state.memorySnapshot.pressureLevel)
                }

                Spacer(minLength: SCSpacing.gutterSm)

                HStack(spacing: SCSpacing.gutterSm) {
                    Text("\(state.memorySnapshot.memoryUsedPercent)% RAM")
                        .font(SCTypography.labelLg)
                        .monospacedDigit()
                        .foregroundStyle(colors.textPrimary)

                    Button {
                        state.toggleOverlayPin()
                    } label: {
                        Image(systemName: state.preferences.isOverlayPinned ? "pin.fill" : "pin")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(
                        SCCircularIconButtonStyle(
                            size: 28,
                            fill: state.preferences.isOverlayPinned ? colors.accentBlue : colors.cardElevated,
                            foreground: state.preferences.isOverlayPinned ? colors.onAccentBlue : colors.textMuted,
                            bordered: false
                        )
                    )
                    .help(state.preferences.isOverlayPinned ? "Unpin overlay" : "Pin overlay position")
                    .accessibilityLabel(state.preferences.isOverlayPinned ? "Unpin overlay" : "Pin overlay")

                    Button(action: onRestoreDashboard) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(
                        SCCircularIconButtonStyle(
                            size: 28,
                            fill: colors.cardElevated,
                            foreground: colors.textMuted,
                            bordered: false
                        )
                    )
                    .help("Expand dashboard")
                    .accessibilityLabel("Expand dashboard")

                    Button(action: onHideOverlay) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(
                        SCCircularIconButtonStyle(
                            size: 28,
                            fill: colors.cardElevated,
                            foreground: colors.textMuted,
                            bordered: false
                        )
                    )
                    .help("Close overlay")
                    .accessibilityLabel("Close overlay")
                }
            }

            // Segmented 4-Color Pastel Memory Bar
            SegmentedMemoryBar(snapshot: state.memorySnapshot)

            // Disk & Swap Telemetry
            HStack(spacing: SCSpacing.gutterSm) {
                HStack(spacing: SCSpacing.gutterXs) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 14))
                        .foregroundStyle(colors.textMuted)
                    Text("Free \(ByteFormatting.string(state.diskSnapshot.importantAvailableBytes))")
                        .font(SCTypography.labelSm)
                        .monospacedDigit()
                        .foregroundStyle(colors.textPrimary)
                }

                Spacer()

                HStack(spacing: SCSpacing.gutterXs) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 14))
                        .foregroundStyle(colors.textMuted)
                    Text("Swap \(ByteFormatting.memoryString(state.memorySnapshot.swapUsedBytes))")
                        .font(SCTypography.labelSm)
                        .monospacedDigit()
                        .foregroundStyle(colors.textPrimary)
                }
            }

            // Quick Action Pills
            HStack(spacing: SCSpacing.gutterXs) {
                Button {
                    Task { await state.purgeRAM(allowAdminPrompt: true) }
                } label: {
                    if state.isPurging {
                        ProgressView().controlSize(.mini)
                    } else {
                        Label("Purge RAM", systemImage: "bolt")
                    }
                }
                .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
                .disabled(state.isPurging)
                .help("Jalankan /usr/sbin/purge (izin Admin) untuk flush buffer disk sistem; tidak membebaskan RAM aplikasi lain")

                Spacer(minLength: SCSpacing.gutterXs)

                Button {
                    Task { await state.cleanAllSafe(dryRun: false) }
                } label: {
                    if state.isCleaning {
                        ProgressView().controlSize(.mini)
                    } else {
                        let safeText = state.scanReport.map { ByteFormatting.string($0.safeReclaimableBytes) } ?? "Safe"
                        Label("Clear \(safeText)", systemImage: "sparkles")
                            .monospacedDigit()
                    }
                }
                .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                .disabled(state.isScanning || state.isCleaning)
                .help("Clean only Safe auto-clear eligible items")

                Spacer(minLength: SCSpacing.gutterXs)

                Button("Open UI", action: onRestoreDashboard)
                    .buttonStyle(SCButtonStyle(variant: .accent(colors.accentBlue), compact: true))
                    .help("Open SiliconClear Dashboard")
            }
            .padding(.top, SCSpacing.gutterXs)
        }
        .padding(SCSpacing.gutterMd)
        .frame(width: 440)
        .background(colors.card, in: RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous)
                .strokeBorder(colors.border, lineWidth: 1)
        )
        .shadow(color: colors.cardShadow, radius: 14, x: 0, y: 6)
    }
}
