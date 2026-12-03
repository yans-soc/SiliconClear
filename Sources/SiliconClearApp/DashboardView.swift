import AppKit
import SiliconClearCore
import SwiftUI

enum DashboardTab: String, CaseIterable, Identifiable {
    case cleaner = "Auto Scan & Cleaner"
    case storage = "Storage & Large Files"
    case memory = "RAM & Pressure"
    case history = "Riwayat"
    case automation = "Pengaturan & Fitur"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .cleaner: return "sparkles"
        case .storage: return "internaldrive"
        case .memory: return "gauge.with.dots.needle.67percent"
        case .history: return "clock.arrow.circlepath"
        case .automation: return "slider.horizontal.3"
        }
    }

    var searchPlaceholder: String {
        switch self {
        case .cleaner: return "Search caches, categories, or paths..."
        case .storage: return "Search large files or folders..."
        case .memory: return "Search processes or PID..."
        case .history: return "Search cleaning history..."
        case .automation: return "Search themes or rules..."
        }
    }
}

struct DashboardView: View {
    @Bindable var state: AppState
    @State private var selectedTab: DashboardTab
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scColors) private var colors

    init(state: AppState, initialTab: DashboardTab = .cleaner) {
        self.state = state
        self._selectedTab = State(initialValue: initialTab)
    }

    private var palette: ThemePalette {
        ThemePalette(theme: state.preferences.selectedTheme)
    }

    private var topSpecSummary: String {
        let snap = state.memorySnapshot
        if selectedTab == .automation {
            return "Preferences • Synced Across Views"
        }
        return "\(snap.chipName) • \(ByteFormatting.memoryString(snap.totalBytes)) Unified • \(snap.pageSize / 1024) KB Page"
    }

    var body: some View {
        HStack(spacing: SCSpacing.gutterMd) {
            iconRailSidebar
            mainWorkspace
        }
        .padding(SCSpacing.gutterMd)
        .background(colors.shell.ignoresSafeArea())
        .tint(palette.accent)
        .frame(minWidth: 900, minHeight: 580)
        .background(DashboardWindowObserver(state: state))
        .onAppear {
            state.openDashboardAction = { [openWindow] in
                openWindow(id: "dashboard")
            }
            if let tab = DashboardTab(rawValue: state.selectedTabName) {
                selectedTab = tab
            }
            state.applyAppearance()
        }
        .onChange(of: state.selectedTabName) { _, newValue in
            if let tab = DashboardTab(rawValue: newValue) {
                selectedTab = tab
            }
        }
    }

    // MARK: - Slim 80pt Icon-Rail Sidebar (ram_pressure & settings_features reference)

    private var iconRailSidebar: some View {
        VStack(spacing: SCSpacing.gutterMd) {
            // Top Brand Mark (40x40 circular)
            ZStack {
                Circle()
                    .fill(Color.white)
                    .frame(width: 40, height: 40)
                if let logo = state.appLogoImage {
                    Image(nsImage: logo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 34, height: 34)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(colors.accentBlue)
                }
            }
            .overlay(Circle().strokeBorder(colors.border, lineWidth: 1))
            .help("SiliconClear — \(state.memorySnapshot.chipName)")

            Spacer(minLength: SCSpacing.gutterSm)

            // Center Navigation Icons (44x44 circles)
            VStack(spacing: SCSpacing.gutterSm) {
                ForEach(DashboardTab.allCases) { tab in
                    IconRailNavButton(
                        title: tab.rawValue,
                        systemImage: tab.systemImage,
                        isSelected: selectedTab == tab
                    ) {
                        selectedTab = tab
                        state.selectedTabName = tab.rawValue
                        state.searchText = ""
                    }
                }

                IconRailNavButton(
                    title: state.isOverlayVisible ? "Hide Floating Overlay" : "Show Floating Overlay",
                    systemImage: state.isOverlayVisible ? "pip.fill" : "pip",
                    isSelected: false,
                    accentActive: state.isOverlayVisible
                ) {
                    state.toggleOverlayVisibility()
                }
            }

            Spacer(minLength: SCSpacing.gutterSm)

            // Bottom Quit Button (44x44 circular)
            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 16, weight: .medium))
            }
            .buttonStyle(
                SCCircularIconButtonStyle(
                    size: 44,
                    fill: colors.cardElevated,
                    foreground: colors.textMuted,
                    bordered: false
                )
            )
            .help("Quit SiliconClear")
            .accessibilityLabel("Quit SiliconClear")
        }
        .padding(.vertical, SCSpacing.gutterMd)
        .padding(.horizontal, SCSpacing.gutterSm)
        .frame(width: 80)
        .frame(maxHeight: .infinity)
        .background(colors.sidebar, in: RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SCRadius.xl, style: .continuous)
                .strokeBorder(colors.border, lineWidth: 1)
        )
    }

    // MARK: - Main Workspace (Top Utility Bar + Active Page + Compact Status Banner)

    private var mainWorkspace: some View {
        VStack(spacing: SCSpacing.gutterMd) {
            BentoTopUtilityBar(
                searchText: $state.searchText,
                searchPlaceholder: selectedTab.searchPlaceholder,
                specSummary: topSpecSummary,
                accentColor: colors.accentBlue,
                appearanceMode: state.preferences.appearanceMode,
                onToggleAppearance: { state.toggleAppearanceMode() }
            )

            Group {
                switch selectedTab {
                case .cleaner:
                    CleanerTabView(state: state)
                case .storage:
                    StorageTabView(state: state)
                case .memory:
                    MemoryTabView(state: state)
                case .history:
                    HistoryTabView(state: state)
                case .automation:
                    AutomationTabView(state: state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let banner = state.statusBanner {
                HStack(spacing: SCSpacing.gutterSm) {
                    Circle()
                        .fill(colors.pastelMint)
                        .frame(width: 7, height: 7)
                    Text(banner)
                        .font(SCTypography.labelSm)
                        .foregroundStyle(colors.textMuted)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, SCSpacing.gutterMd)
                .padding(.vertical, SCSpacing.gutterSm)
                .background(colors.card, in: Capsule())
                .overlay(Capsule().strokeBorder(colors.border, lineWidth: 1))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct IconRailNavButton: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    var accentActive: Bool = false
    let action: () -> Void

    @Environment(\.scColors) private var colors
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: (isSelected || accentActive) ? .semibold : .medium))
                .frame(width: 44, height: 44)
                .background(
                    Circle().fill(
                        isSelected
                            ? colors.heroSurface
                            : (accentActive ? colors.accentBlue : (isHovered ? colors.cardElevated : Color.clear))
                    )
                )
                .foregroundStyle(
                    isSelected
                        ? colors.onHeroSurface
                        : (accentActive ? colors.onAccentBlue : (isHovered ? colors.textPrimary : colors.textMuted))
                )
                .shadow(color: (isSelected || accentActive) ? colors.cardShadow : .clear, radius: 4, x: 0, y: 2)
                .animation(SCMotion.stateChange, value: isHovered)
                .animation(SCMotion.stateChange, value: isSelected)
                .animation(SCMotion.stateChange, value: accentActive)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
