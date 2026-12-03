import AppKit
import SiliconClearCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: SCSpacing.gutterMd) {
            // App Header (menu_bar_popover/code.html)
            HStack(spacing: SCSpacing.gutterSm) {
                ZStack {
                    RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous)
                        .fill(Color.white)
                        .frame(width: 36, height: 36)
                    if let logo = state.appLogoImage {
                        Image(nsImage: logo)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 32, height: 32)
                            .clipShape(RoundedRectangle(cornerRadius: SCRadius.regular, style: .continuous))
                    } else {
                        Image(systemName: "waveform.path")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(colors.accentBlue)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous)
                        .strokeBorder(colors.border, lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text("SiliconClear")
                        .font(SCTypography.titleMd)
                        .tracking(-0.1)
                        .foregroundStyle(colors.textPrimary)
                    Text("\(state.memorySnapshot.chipName) • \(ByteFormatting.memoryString(state.memorySnapshot.totalBytes)) Unified")
                        .font(SCTypography.labelSm)
                        .foregroundStyle(colors.textMuted)
                }

                Spacer()

                MemoryPressureBadge(level: state.memorySnapshot.pressureLevel, showDot: true)
            }

            // RAM & Memory Pressure Inset Card
            VStack(alignment: .leading, spacing: SCSpacing.gutterSm) {
                HStack {
                    HStack(spacing: SCSpacing.gutterXs) {
                        Image(systemName: "memorychip")
                            .font(.system(size: 14))
                            .foregroundStyle(colors.textMuted)
                        Text("RAM & Memory Pressure")
                            .font(SCTypography.labelLg)
                            .foregroundStyle(colors.textPrimary)
                    }
                    Spacer()
                    Text("\(state.memorySnapshot.memoryUsedPercent)% Used")
                        .font(SCTypography.labelSm)
                        .monospacedDigit()
                        .foregroundStyle(colors.textPrimary)
                }

                SegmentedMemoryBar(snapshot: state.memorySnapshot)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: SCSpacing.gutterMd), GridItem(.flexible(), spacing: SCSpacing.gutterMd)], spacing: SCSpacing.gutterXs) {
                    memoryLegendRow(color: colors.pastelBlue, label: "Active", value: ByteFormatting.memoryString(state.memorySnapshot.activeBytes))
                    memoryLegendRow(color: colors.pastelPeach, label: "Wired", value: ByteFormatting.memoryString(state.memorySnapshot.wiredBytes))
                    memoryLegendRow(color: colors.pastelYellow, label: "Compressed", value: ByteFormatting.memoryString(state.memorySnapshot.compressedBytes))
                    memoryLegendRow(color: colors.pastelMint, label: "Purgeable", value: ByteFormatting.memoryString(state.memorySnapshot.reclaimableEstimateBytes))
                }

                Divider().overlay(colors.border)

                HStack {
                    Text("Swap: \(ByteFormatting.memoryString(state.memorySnapshot.swapUsedBytes)) / \(ByteFormatting.memoryString(state.memorySnapshot.swapTotalBytes))")
                        .font(SCTypography.labelSm)
                        .monospacedDigit()
                        .foregroundStyle(colors.textMuted)
                    Spacer()
                    Button {
                        Task { await state.purgeRAM(allowAdminPrompt: true) }
                    } label: {
                        Label("Purge RAM", systemImage: "bolt")
                    }
                    .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
                    .disabled(state.isPurging)
                    .help("Jalankan /usr/sbin/purge (izin Admin) untuk flush buffer disk sistem; tidak membebaskan RAM aplikasi lain")
                }
            }
            .padding(SCSpacing.gutterSm + 4)
            .background(colors.sidebar, in: RoundedRectangle(cornerRadius: SCRadius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: SCRadius.lg, style: .continuous)
                    .strokeBorder(colors.border, lineWidth: 1)
            )

            // Cache & Junk Inset Card
            VStack(alignment: .leading, spacing: SCSpacing.gutterXs) {
                HStack {
                    HStack(spacing: SCSpacing.gutterXs) {
                        Image(systemName: "internaldrive")
                            .font(.system(size: 14))
                            .foregroundStyle(colors.textMuted)
                        Text("Cache & Junk")
                            .font(SCTypography.labelLg)
                            .foregroundStyle(colors.textPrimary)
                    }
                    Spacer()
                    Text("Free \(ByteFormatting.string(state.diskSnapshot.importantAvailableBytes))")
                        .font(SCTypography.labelSm)
                        .monospacedDigit()
                        .foregroundStyle(colors.textMuted)
                }

                if let report = state.scanReport {
                    Text("Safe to clean: \(ByteFormatting.string(report.safeReclaimableBytes))")
                        .font(SCTypography.labelSm)
                        .monospacedDigit()
                        .foregroundStyle(colors.onPositiveBg)
                    Text("Total detected: \(ByteFormatting.string(report.totalReclaimableBytes)) (\(report.items.count) items)")
                        .font(SCTypography.labelSm)
                        .monospacedDigit()
                        .foregroundStyle(colors.textMuted)
                } else {
                    Text("Click Auto Scan to detect safe macOS caches.")
                        .font(SCTypography.labelSm)
                        .foregroundStyle(colors.textMuted)
                }

                HStack(spacing: SCSpacing.gutterSm) {
                    Button {
                        Task { await state.runScan() }
                    } label: {
                        Label("Auto Scan", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
                    .disabled(state.isScanning || state.isCleaning)

                    Button {
                        Task { await state.cleanAllSafe(dryRun: false) }
                    } label: {
                        Label("+ Clear Safe", systemImage: "sparkles")
                    }
                    .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                    .disabled(state.isScanning || state.isCleaning || (state.scanReport?.safeReclaimableBytes ?? 0) == 0)
                }
                .padding(.top, SCSpacing.gutterXs)
            }
            .padding(SCSpacing.gutterSm + 4)
            .background(colors.sidebar, in: RoundedRectangle(cornerRadius: SCRadius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: SCRadius.lg, style: .continuous)
                    .strokeBorder(colors.border, lineWidth: 1)
            )

            // Top RAM Processes
            VStack(alignment: .leading, spacing: SCSpacing.gutterXs) {
                Text("Top RAM Processes")
                    .font(SCTypography.labelSm)
                    .foregroundStyle(colors.textMuted)

                ForEach(state.topProcesses.prefix(3)) { proc in
                    HStack {
                        Text(proc.name)
                            .font(SCTypography.bodySm)
                            .foregroundStyle(colors.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Text(ByteFormatting.memoryString(proc.footprintBytes))
                            .font(SCTypography.labelSm)
                            .monospacedDigit()
                            .foregroundStyle(colors.textMuted)
                    }
                }

                if let report = state.scanReport {
                    Text("Scan complete (\(report.durationMs) ms): \(ByteFormatting.string(report.safeReclaimableBytes)) safe to clean.")
                        .font(SCTypography.labelSm)
                        .monospacedDigit()
                        .foregroundStyle(colors.textMuted)
                        .lineLimit(1)
                        .padding(.top, 2)
                }
            }

            Divider().overlay(colors.border)

            // Footer Bar
            HStack {
                Button {
                    state.restoreDashboard()
                    dismiss()
                } label: {
                    Label("Open Dashboard", systemImage: "rectangle.grid.2x2")
                        .font(SCTypography.labelSm)
                        .foregroundStyle(colors.chartBlue)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    state.toggleOverlayVisibility()
                    dismiss()
                } label: {
                    Label(state.isOverlayVisible ? "Hide Overlay" : "Overlay", systemImage: state.isOverlayVisible ? "pip.fill" : "pip")
                        .font(SCTypography.labelSm)
                        .foregroundStyle(colors.chartBlue)
                }
                .buttonStyle(.plain)

                Spacer()

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(SCTypography.labelSm)
                .foregroundStyle(colors.textMuted)
            }
        }
        .padding(SCSpacing.gutterMd)
        .frame(width: 380)
        .background(colors.card, in: RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous)
                .strokeBorder(colors.border, lineWidth: 1)
        )
    }

    private func memoryLegendRow(color: Color, label: String, value: String) -> some View {
        HStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(label)
                    .font(SCTypography.labelSm)
                    .foregroundStyle(colors.textMuted)
            }
            Spacer()
            Text(value)
                .font(SCTypography.labelSm)
                .monospacedDigit()
                .foregroundStyle(colors.textPrimary)
        }
    }
}
