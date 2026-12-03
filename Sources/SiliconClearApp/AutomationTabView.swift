import SiliconClearCore
import SwiftUI

struct AutomationTabView: View {
    @Bindable var state: AppState
    @State private var showReinstallConfirm = false
    @State private var showUninstallConfirm = false
    @State private var hoveredTheme: AppTheme?
    @Environment(\.scColors) private var colors

    private func binding<T>(_ keyPath: WritableKeyPath<AppPreferences, T>) -> Binding<T> {
        Binding(
            get: { state.preferences[keyPath: keyPath] },
            set: { newValue in
                var copy = state.preferences
                copy[keyPath: keyPath] = newValue
                state.savePreferences(copy)
            }
        )
    }

    private var activeScanRuleCount: Int {
        [
            state.preferences.scanAppCaches,
            state.preferences.scanBrowserCaches,
            state.preferences.scanDeveloperJunk,
            state.preferences.scanLogsAndDiagnostics,
            state.preferences.scanTempFiles,
            state.preferences.scanTrash,
            state.preferences.scanLargeDownloads
        ].filter { $0 }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SCSpacing.gutterMd) {
                // Page Title
                HStack(alignment: .center, spacing: SCSpacing.gutterMd) {
                    Text("Settings & Features")
                        .font(SCTypography.headlineLg)
                        .tracking(-0.4)
                        .foregroundStyle(colors.textPrimary)
                    Spacer()

                    // Instant Dark / Light Mode Switcher Pill
                    HStack(spacing: 4) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            let selected = state.preferences.appearanceMode == mode
                            Button {
                                state.setAppearanceMode(mode)
                            } label: {
                                Label(mode.label, systemImage: mode.systemImage)
                                    .font(SCTypography.labelSm)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(selected ? colors.heroSurface : Color.clear, in: Capsule())
                                    .foregroundStyle(selected ? colors.onHeroSurface : colors.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(colors.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(colors.border, lineWidth: 1))
                }

                // Top Bento Row: Left 2x2 KPI Grid + Right 10 Theme Presets Studio Card
                HStack(alignment: .top, spacing: SCSpacing.gutterMd) {
                    // Left 2x2 KPI Grid
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: SCSpacing.gutterMd),
                            GridItem(.flexible(), spacing: SCSpacing.gutterMd)
                        ],
                        spacing: SCSpacing.gutterMd
                    ) {
                        // KPI 1: White Focal Card (Active Theme)
                        HeroFocalCard(
                            label: "Active Theme",
                            value: state.preferences.selectedTheme.name,
                            badgeText: "Synced",
                            subtitle: "\(state.preferences.appearanceMode.label) • Dashboard, Menu Bar & Overlay"
                        ) {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(colors.onAccentBlue)
                                .frame(width: 36, height: 36)
                                .background(colors.accentBlue, in: Circle())
                        }

                        // KPI 2: Auto-Scan Scope
                        BentoCard {
                            HStack {
                                Text("Auto-Scan Scope")
                                    .font(SCTypography.bodySm)
                                    .foregroundStyle(colors.textMuted)
                                Spacer()
                                Image(systemName: "checklist")
                                    .font(.system(size: 14))
                                    .foregroundStyle(colors.textPrimary)
                                    .frame(width: 36, height: 36)
                                    .background(colors.cardElevated, in: Circle())
                            }
                            HStack(spacing: SCSpacing.gutterSm) {
                                Text("\(activeScanRuleCount) / 7")
                                    .font(SCTypography.headlineLg)
                                    .monospacedDigit()
                                    .foregroundStyle(colors.textPrimary)
                                StatusPill(
                                    text: "\(Int((Double(activeScanRuleCount) / 7.0 * 100).rounded()))%",
                                    kind: activeScanRuleCount > 0 ? .positive : .neutral
                                )
                            }
                            Text("macOS rules active")
                                .font(SCTypography.labelSm)
                                .foregroundStyle(colors.textMuted)
                        }

                        // KPI 3: Floating Overlay (Clickable Show / Hide Toggle)
                        let isAutoMinimizeArmed = !state.isOverlayVisible
                            && !state.isOverlayManuallyHidden
                            && state.preferences.overlayDisplayMode == .whenMinimized
                        Button {
                            state.toggleOverlayVisibility()
                        } label: {
                            BentoCard {
                                HStack {
                                    Text("Floating Overlay")
                                        .font(SCTypography.bodySm)
                                        .foregroundStyle(colors.textMuted)
                                    Spacer()
                                    Image(systemName: state.isOverlayVisible ? "pip.fill" : "pip")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(state.isOverlayVisible ? colors.onAccentBlue : colors.textPrimary)
                                        .frame(width: 36, height: 36)
                                        .background(state.isOverlayVisible ? colors.accentBlue : colors.cardElevated, in: Circle())
                                }
                                HStack(spacing: SCSpacing.gutterSm) {
                                    Text(state.isOverlayVisible ? "ON" : (isAutoMinimizeArmed ? "AUTO" : "OFF"))
                                        .font(SCTypography.headlineMd)
                                        .foregroundStyle(colors.textPrimary)
                                        .lineLimit(1)
                                    StatusPill(
                                        text: state.preferences.isOverlayPinned ? "Pinned" : state.preferences.overlayCorner.label,
                                        kind: (state.isOverlayVisible || isAutoMinimizeArmed) ? .positive : .neutral
                                    )
                                }
                                Text(
                                    state.isOverlayVisible
                                        ? "Klik untuk sembunyikan overlay"
                                        : (isAutoMinimizeArmed ? "Aktif saat minimize • Klik tampilkan" : "Klik untuk tampilkan overlay")
                                )
                                    .font(SCTypography.labelSm)
                                    .foregroundStyle(colors.textMuted)
                                    .lineLimit(1)
                            }
                            .contentShape(RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(state.isOverlayVisible ? "Klik untuk menyembunyikan Floating Overlay" : "Klik untuk menampilkan Floating Overlay")

                        // KPI 4: LaunchAgent (Clickable Direct ON / OFF Toggle)
                        Button {
                            state.toggleLaunchAtLogin(!state.launchAgentStatus.isInstalled)
                        } label: {
                            BentoCard {
                                HStack {
                                    Text("LaunchAgent")
                                        .font(SCTypography.bodySm)
                                        .foregroundStyle(colors.textMuted)
                                    Spacer()
                                    Image(systemName: state.launchAgentStatus.isInstalled ? "bolt.shield.fill" : "bolt.shield")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(state.launchAgentStatus.isInstalled ? colors.onAccentBlue : colors.textPrimary)
                                        .frame(width: 36, height: 36)
                                        .background(state.launchAgentStatus.isInstalled ? colors.accentBlue : colors.cardElevated, in: Circle())
                                }
                                HStack(spacing: SCSpacing.gutterSm) {
                                    Text(state.launchAgentStatus.isInstalled ? "ON" : "OFF")
                                        .font(SCTypography.headlineMd)
                                        .foregroundStyle(colors.textPrimary)
                                    StatusPill(
                                        text: state.launchAgentStatus.isInstalled ? "Auto" : "Manual",
                                        kind: state.launchAgentStatus.isInstalled ? .positive : .negative
                                    )
                                }
                                Text(state.launchAgentStatus.isInstalled ? "Klik untuk matikan auto-start" : "Klik untuk aktifkan saat login")
                                    .font(SCTypography.labelSm)
                                    .foregroundStyle(colors.textMuted)
                                    .lineLimit(1)
                            }
                            .contentShape(RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(state.launchAgentStatus.isInstalled ? "Nonaktifkan LaunchAgent login auto-start" : "Aktifkan LaunchAgent login auto-start")
                    }
                    .frame(maxWidth: .infinity)

                    // Right 10 Theme Presets Studio Card
                    BentoCard {
                        HStack(alignment: .top, spacing: SCSpacing.gutterSm) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Appearance & Themes (10 Presets)")
                                    .font(SCTypography.titleMd)
                                    .foregroundStyle(colors.textPrimary)
                                Text("Synced across Dashboard, Menu Bar & Overlay")
                                    .font(SCTypography.labelSm)
                                    .foregroundStyle(colors.textMuted)
                            }
                            Spacer()
                            Button {
                                state.toggleAppearanceMode()
                            } label: {
                                Image(systemName: state.preferences.appearanceMode == .dark ? "sun.max" : "moon.fill")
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
                            .help("Switch Dark / Light Mode")
                        }

                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: SCSpacing.gutterSm), count: 5),
                            spacing: SCSpacing.gutterSm
                        ) {
                            ForEach(AppTheme.allCases) { theme in
                                let swatch = ThemePalette(theme: theme)
                                let isSelected = state.preferences.selectedTheme == theme
                                let isHovered = hoveredTheme == theme

                                Button {
                                    var copy = state.preferences
                                    copy.selectedTheme = theme
                                    state.savePreferences(copy)
                                    state.statusBanner = "Tema diubah ke \(theme.name)."
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        RoundedRectangle(cornerRadius: SCRadius.sm, style: .continuous)
                                            .fill(swatch.swatchGradient)
                                            .frame(height: 36)
                                        Text(theme.name)
                                            .font(SCTypography.labelSm)
                                            .foregroundStyle(isSelected ? colors.onHeroSurface : colors.textPrimary)
                                            .lineLimit(1)
                                    }
                                    .padding(SCSpacing.gutterXs + 2)
                                    .background(
                                        RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous)
                                            .fill(isSelected ? colors.heroSurface : (isHovered ? colors.border : colors.cardElevated))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous)
                                            .strokeBorder(isSelected ? colors.accentBlue : Color.clear, lineWidth: 2)
                                    )
                                }
                                .buttonStyle(.plain)
                                .onHover { hovering in
                                    hoveredTheme = hovering ? theme : (hoveredTheme == theme ? nil : hoveredTheme)
                                }
                                .accessibilityLabel("Theme \(theme.name)\(isSelected ? ", active" : "")")
                            }
                        }

                        Divider().overlay(colors.border)

                        // Direct Overlay Mode & Corner Controls (applied live, no Reset button needed)
                        HStack(spacing: SCSpacing.gutterMd) {
                            HStack(spacing: 6) {
                                Text("Mode")
                                    .font(SCTypography.labelSm)
                                    .foregroundStyle(colors.textMuted)
                                Picker(
                                    "Overlay Mode",
                                    selection: Binding(
                                        get: { state.preferences.overlayDisplayMode },
                                        set: { state.setOverlayDisplayMode($0) }
                                    )
                                ) {
                                    ForEach(OverlayDisplayMode.allCases) { mode in
                                        Text(mode.label).tag(mode)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                            }

                            Spacer(minLength: SCSpacing.gutterXs)

                            HStack(spacing: 6) {
                                Text("Sudut")
                                    .font(SCTypography.labelSm)
                                    .foregroundStyle(colors.textMuted)
                                Picker(
                                    "Overlay Corner",
                                    selection: Binding(
                                        get: { state.preferences.overlayCorner },
                                        set: { state.setOverlayCorner($0) }
                                    )
                                ) {
                                    ForEach(OverlayCorner.allCases, id: \.self) { corner in
                                        Text(corner.label).tag(corner)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .fixedSize()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                // Bottom Auto-Scan Categories & Guardrails Card (settings_features/code.html)
                BentoCard {
                    HStack(spacing: SCSpacing.gutterSm) {
                        HStack(alignment: .firstTextBaseline, spacing: SCSpacing.gutterMd) {
                            Text("Auto-Scan Categories & Guardrails")
                                .font(SCTypography.titleMd)
                                .foregroundStyle(colors.textPrimary)
                            Text(state.launchAgentStatus.plistURL.path)
                                .font(SCTypography.monoSm)
                                .foregroundStyle(colors.textMuted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        HStack(spacing: SCSpacing.gutterSm) {
                            Button(state.isOverlayVisible ? "Hide Overlay" : "Show Overlay") {
                                state.toggleOverlayVisibility()
                            }
                            .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))

                            Button(state.launchAgentStatus.isInstalled ? "Disable LaunchAgent" : "+ Enable LaunchAgent") {
                                state.toggleLaunchAtLogin(!state.launchAgentStatus.isInstalled)
                            }
                            .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                        }
                    }

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: SCSpacing.gutterSm),
                            GridItem(.flexible(), spacing: SCSpacing.gutterSm)
                        ],
                        spacing: SCSpacing.gutterSm
                    ) {
                        categoryTile(title: "App Caches (~/Library/Caches)", isOn: binding(\.scanAppCaches))
                        categoryTile(title: "Browser Caches (Cookies Safe)", isOn: binding(\.scanBrowserCaches))
                        categoryTile(title: "Developer & Build Junk", isOn: binding(\.scanDeveloperJunk))
                        categoryTile(title: "Logs & Crash Reports (> 3 days)", isOn: binding(\.scanLogsAndDiagnostics))
                        categoryTile(title: "Temporary Files (> 24 hours)", isOn: binding(\.scanTempFiles))
                        categoryTile(title: "macOS Trash (~/.Trash)", isOn: binding(\.scanTrash))
                        categoryTile(title: "Large Old Downloads (Review Only)", isOn: binding(\.scanLargeDownloads))
                        lockedGuardrailTile(title: "Keychain, .ssh & System Plists")
                    }
                }

                // Automation Rules & Clean Installation Bento Row
                HStack(alignment: .top, spacing: SCSpacing.gutterMd) {
                    BentoCard {
                        Text("Automation & Behavior")
                            .font(SCTypography.titleMd)
                            .foregroundStyle(colors.textPrimary)

                        VStack(alignment: .leading, spacing: SCSpacing.gutterSm) {
                            behaviorSwitchRow(title: "Auto Scan on app launch", isOn: binding(\.autoScanOnLaunch))
                            behaviorSwitchRow(title: "Scheduled Auto-Clear (Safe items only)", isOn: binding(\.autoCleanSafeJunk))
                            behaviorSwitchRow(title: "Move to Trash instead of permanent delete", isOn: binding(\.moveToTrashInsteadOfDelete))
                            behaviorSwitchRow(title: "Show RAM % in Menu Bar", isOn: binding(\.showMemoryInMenuBar))
                            behaviorSwitchRow(
                                title: "Pin Floating Overlay position",
                                isOn: Binding(
                                    get: { state.preferences.isOverlayPinned },
                                    set: { newValue in
                                        if newValue != state.preferences.isOverlayPinned {
                                            state.toggleOverlayPin()
                                        }
                                    }
                                )
                            )
                            behaviorSwitchRow(title: "macOS Notifications for Auto-Clean / Critical", isOn: binding(\.enableNotifications))
                        }

                        Divider().overlay(colors.border)

                        VStack(alignment: .leading, spacing: SCSpacing.gutterSm) {
                            HStack(spacing: SCSpacing.gutterSm) {
                                Text("Schedule")
                                    .font(SCTypography.labelSm)
                                    .foregroundStyle(colors.textMuted)
                                Spacer()
                                Picker("Schedule", selection: binding(\.schedule)) {
                                    ForEach(AutoCleanSchedule.allCases, id: \.self) { sched in
                                        Text(sched.label).tag(sched)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .fixedSize()
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("Safe Junk Threshold")
                                        .font(SCTypography.labelSm)
                                        .foregroundStyle(colors.textMuted)
                                    Spacer()
                                    Text(String(format: "%.1f GB", state.preferences.safeJunkThresholdGB))
                                        .font(SCTypography.labelSm)
                                        .monospacedDigit()
                                        .foregroundStyle(colors.textPrimary)
                                }
                                Slider(value: binding(\.safeJunkThresholdGB), in: 0.5...10.0, step: 0.5)
                            }
                        }
                        .disabled(!state.preferences.autoCleanSafeJunk)
                        .opacity(state.preferences.autoCleanSafeJunk ? 1.0 : 0.45)
                    }
                    .frame(maxWidth: .infinity)

                    BentoCard {
                        Text("Installation & Clean Reinstall")
                            .font(SCTypography.titleMd)
                            .foregroundStyle(colors.textPrimary)

                        if state.installStatus.isInstalled {
                            let ver = state.installStatus.installedVersion.map { "v\($0)" } ?? "installed"
                            HStack(spacing: SCSpacing.gutterSm) {
                                StatusPill(text: "Installed", kind: .positive)
                                Text("/Applications/SiliconClear.app (\(ver))")
                                    .font(SCTypography.monoSm)
                                    .foregroundStyle(colors.textPrimary)
                                    .lineLimit(1)
                            }
                        } else {
                            HStack(spacing: SCSpacing.gutterSm) {
                                StatusPill(text: "Not Installed", kind: .neutral)
                                Text("Running from local bundle")
                                    .font(SCTypography.bodySm)
                                    .foregroundStyle(colors.textMuted)
                            }
                        }

                        Text("Clean Reinstall removes any previous installation first and prompts for confirmation so no stale binaries remain.")
                            .font(SCTypography.labelSm)
                            .foregroundStyle(colors.textMuted)

                        HStack(spacing: SCSpacing.gutterSm) {
                            if state.installStatus.isInstalled {
                                Button("Clean Reinstall") {
                                    showReinstallConfirm = true
                                }
                                .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                                .disabled(state.installStatus.isRunningFromDestination)

                                Button("Uninstall") {
                                    showUninstallConfirm = true
                                }
                                .buttonStyle(SCButtonStyle(variant: .danger, compact: true))
                            } else {
                                Button("Install to /Applications") {
                                    state.installToApplications(removeExistingFirst: false)
                                }
                                .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, SCSpacing.gutterXs)
        }
        .alert("Aplikasi Sudah Terinstall", isPresented: $showReinstallConfirm) {
            Button("Batal", role: .cancel) {}
            Button("Hapus Lama & Reinstall", role: .destructive) {
                state.installToApplications(removeExistingFirst: true)
            }
        } message: {
            let ver = state.installStatus.installedVersion.map { " (v\($0))" } ?? ""
            Text("SiliconClear\(ver) sudah terinstall di /Applications/SiliconClear.app. Hapus instalasi sebelumnya terlebih dahulu lalu lanjutkan reinstall?")
        }
        .alert("Uninstall SiliconClear?", isPresented: $showUninstallConfirm) {
            Button("Batal", role: .cancel) {}
            Button("Hapus dari /Applications", role: .destructive) {
                state.uninstallFromApplications()
            }
        } message: {
            if state.installStatus.isRunningFromDestination {
                Text("SiliconClear sedang berjalan dari /Applications/SiliconClear.app. Uninstall akan menghapus aplikasi beserta LaunchAgent lalu menutup aplikasi.")
            } else {
                Text("Ini akan menghapus /Applications/SiliconClear.app dan LaunchAgent terkait secara bersih.")
            }
        }
    }

    private func behaviorSwitchRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: SCSpacing.gutterSm) {
            Text(title)
                .font(SCTypography.bodySm)
                .foregroundStyle(colors.textPrimary)
                .lineLimit(1)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityLabel(title)
        }
    }

    private func categoryTile(title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Toggle(isOn: isOn) {
                Text(title)
                    .font(SCTypography.bodySm)
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(1)
            }
            .toggleStyle(.checkbox)
            Spacer()
            StatusPill(text: isOn.wrappedValue ? "Enabled" : "Off", kind: isOn.wrappedValue ? .positive : .neutral)
        }
        .padding(.horizontal, SCSpacing.gutterSm + 4)
        .padding(.vertical, SCSpacing.gutterSm)
        .background(colors.cardElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous)
                .strokeBorder(colors.border, lineWidth: 1)
        )
    }

    private func lockedGuardrailTile(title: String) -> some View {
        HStack {
            HStack(spacing: SCSpacing.gutterSm) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(colors.onNegativeBg)
                Text(title)
                    .font(SCTypography.bodySm)
                    .foregroundStyle(colors.textPrimary)
                    .lineLimit(1)
            }
            Spacer()
            StatusPill(text: "Locked", kind: .negative)
        }
        .padding(.horizontal, SCSpacing.gutterSm + 4)
        .padding(.vertical, SCSpacing.gutterSm)
        .background(colors.cardElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous)
                .strokeBorder(colors.border, lineWidth: 1)
        )
    }
}
