import SiliconClearCore
import SwiftUI

struct MemoryTabView: View {
    @Bindable var state: AppState
    @State private var pendingQuitProcess: ProcessMemoryInfo?
    @Environment(\.scColors) private var colors

    private var filteredProcesses: [ProcessMemoryInfo] {
        let query = state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return state.topProcesses }
        return state.topProcesses.filter { proc in
            proc.name.localizedCaseInsensitiveContains(query)
                || "\(proc.pid)".contains(query)
                || (proc.bundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private func subsystemLabel(for proc: ProcessMemoryInfo) -> String {
        guard let bundleID = proc.bundleIdentifier else {
            return proc.isUserApp ? "User App" : "System Process"
        }
        if bundleID.contains("Virtualization") { return "Virtualization" }
        if bundleID.contains("VSCode") || bundleID.contains("code") { return "VS Code" }
        if bundleID.contains("Chrome") || bundleID.contains("Safari") || bundleID.contains("Brave") { return "Browser" }
        if bundleID.hasPrefix("com.apple.") { return "macOS System" }
        return proc.isUserApp ? "User App" : "Background Agent"
    }

    var body: some View {
        let snap = state.memorySnapshot

        ScrollView {
            VStack(alignment: .leading, spacing: SCSpacing.gutterMd) {
                // Page Title & Actions
                HStack(alignment: .center, spacing: SCSpacing.gutterMd) {
                    Text("RAM & Pressure")
                        .font(SCTypography.headlineLg)
                        .tracking(-0.4)
                        .foregroundStyle(colors.textPrimary)
                    Spacer()
                    HStack(spacing: SCSpacing.gutterSm) {
                        StatusPill(
                            text: "Updated \(snap.timestamp.formatted(date: .omitted, time: .standard))",
                            kind: .neutral
                        )
                        Button {
                            state.refreshTelemetry()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .medium))
                        }
                        .buttonStyle(SCCircularIconButtonStyle(size: 36))
                        .help("Refresh memory telemetry")
                        .accessibilityLabel("Refresh telemetry")
                    }
                }

                // 4 Signature Pastel-Topped Status Cards
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: SCSpacing.gutterMd), count: 4),
                    spacing: SCSpacing.gutterMd
                ) {
                    PastelStatusCard(
                        title: "Memory Used",
                        value: "\(snap.memoryUsedPercent)%",
                        badgeText: snap.pressureLevel.label,
                        badgeKind: snap.pressureLevel == .normal ? .positive : .negative,
                        subtitle: "\(ByteFormatting.memoryString(snap.appUsedBytes)) of \(ByteFormatting.memoryString(snap.totalBytes))",
                        headerColor: colors.pastelBlue,
                        onHeaderColor: colors.onPastelBlue
                    )

                    PastelStatusCard(
                        title: "Compressed RAM",
                        value: ByteFormatting.memoryString(snap.compressedBytes),
                        badgeText: snap.compressedBytes > snap.activeBytes ? "High VM" : "Balanced",
                        badgeKind: snap.compressedBytes > snap.activeBytes ? .negative : .positive,
                        subtitle: "Active app: \(ByteFormatting.memoryString(snap.activeBytes))",
                        headerColor: colors.pastelPeach,
                        onHeaderColor: colors.onPastelPeach
                    )

                    PastelStatusCard(
                        title: "Swap Used",
                        value: ByteFormatting.memoryString(snap.swapUsedBytes),
                        badgeText: "\(snap.swapUsedPercent)% cap",
                        badgeKind: snap.swapUsedRatio > 0.75 ? .negative : .positive,
                        subtitle: "\(ByteFormatting.memoryString(snap.swapTotalBytes)) SSD limit",
                        headerColor: colors.pastelYellow,
                        onHeaderColor: colors.onPastelYellow
                    )

                    PastelStatusCard(
                        title: "Purgeable Cache",
                        value: ByteFormatting.memoryString(snap.reclaimableEstimateBytes),
                        badgeText: "Ready",
                        badgeKind: .positive,
                        subtitle: "Free: \(ByteFormatting.memoryString(snap.freeBytes))",
                        headerColor: colors.pastelMint,
                        onHeaderColor: colors.onPastelMint
                    )
                }

                // Middle Bento Row: 2 Left Action/Telemetry Cards + Right Periwinkle Bar Chart
                HStack(alignment: .top, spacing: SCSpacing.gutterMd) {
                    HStack(spacing: SCSpacing.gutterMd) {
                        // Focal White Action Card (Purge Inactive RAM)
                        HeroFocalCard(
                            label: "Purge Inactive RAM",
                            value: ByteFormatting.memoryString(snap.reclaimableEstimateBytes),
                            badgeText: state.isPurging ? "Running" : "Touch ID",
                            subtitle: "Admin disk buffer flush • Tidak menyentuh RAM app lain"
                        ) {
                            Button {
                                Task { await state.purgeRAM(allowAdminPrompt: true) }
                            } label: {
                                if state.isPurging {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                            }
                            .buttonStyle(
                                SCCircularIconButtonStyle(
                                    size: 36,
                                    fill: colors.accentBlue,
                                    foreground: colors.onAccentBlue,
                                    bordered: false
                                )
                            )
                            .disabled(state.isPurging)
                            .help("Jalankan /usr/sbin/purge (izin Admin) untuk flush buffer disk sistem; tidak membebaskan RAM milik aplikasi lain")
                        }

                        // Dark Wired & System Telemetry Card
                        BentoCard(stretchVertically: true) {
                            HStack(spacing: SCSpacing.gutterSm) {
                                Text("Wired & Kernel")
                                    .font(SCTypography.bodySm)
                                    .foregroundStyle(colors.textMuted)
                                Spacer()
                                Image(systemName: "cpu")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(colors.textPrimary)
                                    .frame(width: 36, height: 36)
                                    .background(colors.cardElevated, in: Circle())
                            }

                            HStack(spacing: SCSpacing.gutterSm) {
                                Text(ByteFormatting.memoryString(snap.wiredBytes))
                                    .font(SCTypography.headlineLg)
                                    .tracking(-0.4)
                                    .monospacedDigit()
                                    .foregroundStyle(colors.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                StatusPill(
                                    text: snap.pressureLevel == .normal ? "Nominal" : snap.pressureLevel.label,
                                    kind: snap.pressureLevel == .normal ? .positive : .warning
                                )
                            }

                            Spacer(minLength: 0)

                            Text("Page \(snap.pageSize / 1024) KB • Cached \(ByteFormatting.memoryString(snap.cachedFilesBytes))")
                                .font(SCTypography.labelSm)
                                .monospacedDigit()
                                .foregroundStyle(colors.textMuted)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    PressureTimelineChart(
                        samples: state.memoryHistory,
                        onOpenOverlay: { state.showOverlayNow() }
                    )
                    .frame(maxWidth: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)

                // Bottom Top Processes Table Card
                BentoCard {
                    HStack(spacing: SCSpacing.gutterSm) {
                        HStack(alignment: .firstTextBaseline, spacing: SCSpacing.gutterMd) {
                            Text("Top Processes")
                                .font(SCTypography.titleMd)
                                .foregroundStyle(colors.textPrimary)
                            Text("Sorted by RAM • Disk Free \(ByteFormatting.string(state.diskSnapshot.importantAvailableBytes))")
                                .font(SCTypography.labelSm)
                                .monospacedDigit()
                                .foregroundStyle(colors.textMuted)
                        }
                        Spacer()
                        HStack(spacing: SCSpacing.gutterSm) {
                            Button("Show Overlay") {
                                state.showOverlayNow()
                            }
                            .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))

                            Button("+ Purge RAM") {
                                Task { await state.purgeRAM(allowAdminPrompt: true) }
                            }
                            .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                            .disabled(state.isPurging)
                            .help("Jalankan /usr/sbin/purge (izin Admin) untuk flush buffer disk sistem; tidak membebaskan RAM milik aplikasi lain")
                        }
                    }

                    // Table Header
                    HStack(spacing: SCSpacing.gutterSm) {
                        Text("PROCESS")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("PID")
                            .frame(width: 72, alignment: .leading)
                        Text("SUBSYSTEM")
                            .frame(width: 140, alignment: .leading)
                        Text("MEMORY")
                            .frame(width: 96, alignment: .leading)
                        Text("ACTION")
                            .frame(width: 80, alignment: .trailing)
                    }
                    .font(SCTypography.labelSm)
                    .foregroundStyle(colors.textMuted)
                    .padding(.bottom, SCSpacing.gutterXs)
                    .overlay(alignment: .bottom) {
                        Divider().overlay(colors.border)
                    }

                    if filteredProcesses.isEmpty {
                        Text(state.topProcesses.isEmpty ? "Loading live processes..." : "No matching processes.")
                            .font(SCTypography.bodySm)
                            .foregroundStyle(colors.textMuted)
                            .padding(.vertical, SCSpacing.gutterSm)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(filteredProcesses) { proc in
                                HStack(spacing: SCSpacing.gutterSm) {
                                    Text(proc.name)
                                        .font(SCTypography.labelLg)
                                        .foregroundStyle(colors.textPrimary)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Text("\(proc.pid)")
                                        .font(SCTypography.monoSm)
                                        .monospacedDigit()
                                        .foregroundStyle(colors.textMuted)
                                        .frame(width: 72, alignment: .leading)

                                    Text(subsystemLabel(for: proc))
                                        .font(SCTypography.bodySm)
                                        .foregroundStyle(colors.textMuted)
                                        .lineLimit(1)
                                        .frame(width: 140, alignment: .leading)

                                    Text(ByteFormatting.memoryString(proc.footprintBytes))
                                        .font(SCTypography.labelSm)
                                        .monospacedDigit()
                                        .foregroundStyle(colors.textPrimary)
                                        .frame(width: 96, alignment: .leading)

                                    HStack {
                                        Spacer()
                                        if proc.isUserApp {
                                            Button("Quit") {
                                                pendingQuitProcess = proc
                                            }
                                            .buttonStyle(SCButtonStyle(variant: .danger, compact: true))
                                            .help("Safely ask \(proc.name) to quit")
                                        } else {
                                            StatusPill(text: "Active", kind: .neutral)
                                        }
                                    }
                                    .frame(width: 80, alignment: .trailing)
                                }
                                .padding(.vertical, 9)

                                if proc.id != filteredProcesses.last?.id {
                                    Divider().overlay(colors.border)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.bottom, SCSpacing.gutterXs)
        }
        .alert("Tutup Aplikasi?", isPresented: Binding(
            get: { pendingQuitProcess != nil },
            set: { if !$0 { pendingQuitProcess = nil } }
        )) {
            Button("Batal", role: .cancel) { pendingQuitProcess = nil }
            Button("Tutup Aplikasi", role: .destructive) {
                if let proc = pendingQuitProcess {
                    state.terminateProcess(proc, force: false)
                }
                pendingQuitProcess = nil
            }
        } message: {
            if let proc = pendingQuitProcess {
                Text("Kirim permintaan keluar ke \(proc.name) (PID \(proc.pid), \(ByteFormatting.memoryString(proc.footprintBytes)))? Perubahan yang belum disimpan mungkin perlu dikonfirmasi di aplikasi tersebut.")
            }
        }
    }
}
