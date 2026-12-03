import SiliconClearCore
import SwiftUI

enum TierFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case safe = "Safe"
    case caution = "Active App"
    case review = "Review"

    var id: String { rawValue }
}

struct CleanerTabView: View {
    @Bindable var state: AppState
    @State private var tierFilter: TierFilter = .all
    @State private var showConfirmSelectedAlert = false
    @State private var showConfirmSafeAlert = false
    @Environment(\.scColors) private var colors

    private func count(for filter: TierFilter) -> Int {
        guard let items = state.scanReport?.items else { return 0 }
        switch filter {
        case .all: return items.count
        case .safe: return items.filter { $0.safetyTier == .safe }.count
        case .caution: return items.filter { $0.safetyTier == .caution }.count
        case .review: return items.filter { $0.safetyTier == .review }.count
        }
    }

    private var filteredItems: [JunkItem] {
        guard let report = state.scanReport else { return [] }
        let query = state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return report.items.filter { item in
            let matchesTier: Bool = switch tierFilter {
            case .all: true
            case .safe: item.safetyTier == .safe
            case .caution: item.safetyTier == .caution
            case .review: item.safetyTier == .review
            }
            let matchesQuery = query.isEmpty
                || item.name.localizedCaseInsensitiveContains(query)
                || item.path.path.localizedCaseInsensitiveContains(query)
                || item.category.rawValue.localizedCaseInsensitiveContains(query)
            return matchesTier && matchesQuery
        }
    }

    private var selectedCount: Int {
        state.scanReport?.items.filter(\.isSelected).count ?? 0
    }

    private var hasSelectedReviewItems: Bool {
        state.scanReport?.items.contains { $0.isSelected && $0.safetyTier == .review } ?? false
    }

    var body: some View {
        VStack(spacing: SCSpacing.gutterMd) {
            // Page Header
            HStack(alignment: .center, spacing: SCSpacing.gutterMd) {
                Text("Auto Scan & Cleaner")
                    .font(SCTypography.headlineLg)
                    .tracking(-0.4)
                    .foregroundStyle(colors.textPrimary)
                Spacer()
                HStack(spacing: SCSpacing.gutterSm) {
                    Button {
                        state.selectAllSafeOnly()
                    } label: {
                        Label("Select Safe Only", systemImage: "checkmark.shield")
                    }
                    .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
                    .disabled(state.scanReport == nil || state.isScanning || state.isCleaning)

                    Button {
                        Task { await state.runScan() }
                    } label: {
                        if state.isScanning {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("Scanning...")
                            }
                        } else {
                            Label("Auto Scan", systemImage: "magnifyingglass")
                        }
                    }
                    .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                    .disabled(state.isScanning || state.isCleaning)
                }
            }

            // 4 Pastel-Topped Summary Cards
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: SCSpacing.gutterMd), count: 4),
                spacing: SCSpacing.gutterMd
            ) {
                PastelStatusCard(
                    title: "Safe to Clean",
                    value: ByteFormatting.string(state.scanReport?.safeReclaimableBytes ?? 0),
                    badgeText: "\(count(for: .safe)) items",
                    badgeKind: .positive,
                    subtitle: "Auto-clear eligible",
                    headerColor: colors.pastelMint,
                    onHeaderColor: colors.onPastelMint
                )

                PastelStatusCard(
                    title: "Total Detected",
                    value: ByteFormatting.string(state.scanReport?.totalReclaimableBytes ?? 0),
                    badgeText: "\(count(for: .all)) items",
                    badgeKind: .neutral,
                    subtitle: state.scanReport.map { "Scanned in \($0.durationMs) ms" } ?? "Ready to scan",
                    headerColor: colors.pastelBlue,
                    onHeaderColor: colors.onPastelBlue
                )

                PastelStatusCard(
                    title: "Selected",
                    value: ByteFormatting.string(state.scanReport?.selectedBytes ?? 0),
                    badgeText: "\(selectedCount) picked",
                    badgeKind: selectedCount > 0 ? .positive : .neutral,
                    subtitle: state.preferences.moveToTrashInsteadOfDelete ? "Move to Trash" : "Permanent delete",
                    headerColor: colors.pastelYellow,
                    onHeaderColor: colors.onPastelYellow
                )

                PastelStatusCard(
                    title: "Disk Free",
                    value: ByteFormatting.string(state.diskSnapshot.importantAvailableBytes),
                    badgeText: "\(Int((state.diskSnapshot.usedRatio * 100).rounded()))% used",
                    badgeKind: state.diskSnapshot.usedRatio > 0.85 ? .negative : .positive,
                    subtitle: "\(state.diskSnapshot.volumeName) • \(ByteFormatting.string(state.diskSnapshot.totalBytes))",
                    headerColor: colors.pastelPeach,
                    onHeaderColor: colors.onPastelPeach
                )
            }

            // Bento Results Card
            BentoCard {
                HStack(spacing: SCSpacing.gutterSm) {
                    HStack(spacing: SCSpacing.gutterXs) {
                        ForEach(TierFilter.allCases) { filter in
                            let isSelected = tierFilter == filter
                            let itemCount = count(for: filter)
                            Button {
                                tierFilter = filter
                            } label: {
                                HStack(spacing: 4) {
                                    Text(filter.rawValue)
                                    if state.scanReport != nil {
                                        Text("(\(itemCount))")
                                            .monospacedDigit()
                                    }
                                }
                                .font(SCTypography.labelSm)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(isSelected ? colors.heroSurface : colors.cardElevated)
                                )
                                .foregroundStyle(isSelected ? colors.onHeroSurface : colors.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer()

                    if let report = state.scanReport, !report.items.isEmpty {
                        HStack(spacing: SCSpacing.gutterSm) {
                            Button {
                                Task { await state.cleanSelected(dryRun: true) }
                            } label: {
                                Label("Dry Run", systemImage: "eye")
                            }
                            .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
                            .disabled(state.isCleaning || selectedCount == 0)

                            Button {
                                showConfirmSafeAlert = true
                            } label: {
                                Label("Clear Safe", systemImage: "sparkles")
                            }
                            .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                            .disabled(state.isCleaning || report.safeReclaimableBytes == 0)

                            Button {
                                showConfirmSelectedAlert = true
                            } label: {
                                if state.isCleaning {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Label("Clean Selected", systemImage: "trash")
                                }
                            }
                            .buttonStyle(SCButtonStyle(variant: .accent(colors.accentBlue), compact: true))
                            .disabled(state.isCleaning || selectedCount == 0)
                        }
                    }
                }

                Divider().overlay(colors.border)

                listArea
            }
            .frame(maxHeight: .infinity)
        }
        .alert("Konfirmasi Hapus Item Terpilih", isPresented: $showConfirmSelectedAlert) {
            Button("Batal", role: .cancel) {}
            Button("Hapus Terpilih", role: .destructive) {
                Task { await state.cleanSelected(dryRun: false) }
            }
        } message: {
            if hasSelectedReviewItems {
                Text("Anda memilih item berlabel Review (mis. Downloads lama atau Xcode DeviceSupport). Pastikan item tersebut tidak lagi dibutuhkan.")
            } else {
                Text("Lanjutkan membersihkan \(selectedCount) item terpilih (\(ByteFormatting.string(state.scanReport?.selectedBytes ?? 0)))?")
            }
        }
        .alert("Konfirmasi Clear Aman", isPresented: $showConfirmSafeAlert) {
            Button("Batal", role: .cancel) {}
            Button("Bersihkan Aman", role: .destructive) {
                Task { await state.cleanAllSafe(dryRun: false) }
            }
        } message: {
            Text("Membersihkan semua item berstatus Aman (\(ByteFormatting.string(state.scanReport?.safeReclaimableBytes ?? 0))). Cookies, Keychain, .ssh, dan dokumen pribadi tetap dilindungi.")
        }
        .sheet(isPresented: $state.showDryRunSheet) {
            DryRunPreviewSheet(state: state)
                .environment(\.scColors, colors)
                .preferredColorScheme(state.preferences.appearanceMode == .light ? .light : .dark)
        }
    }

    @ViewBuilder
    private var listArea: some View {
        if state.isScanning && state.scanReport == nil {
            VStack(spacing: SCSpacing.gutterSm) {
                ProgressView()
                Text("Scanning macOS caches...")
                    .font(SCTypography.labelLg)
                    .foregroundStyle(colors.textPrimary)
                Text("Checking running apps and SafetyGuard allowlists.")
                    .font(SCTypography.bodySm)
                    .foregroundStyle(colors.textMuted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let report = state.scanReport, !report.items.isEmpty {
            if filteredItems.isEmpty {
                VStack(spacing: SCSpacing.gutterSm) {
                    Image(systemName: "magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(colors.textMuted)
                    Text("No matching items")
                        .font(SCTypography.labelLg)
                        .foregroundStyle(colors.textPrimary)
                    Button("Reset Filters") {
                        state.searchText = ""
                        tierFilter = .all
                    }
                    .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredItems) { item in
                            CacheItemRow(
                                item: item,
                                onToggle: { state.toggleSelection(itemID: item.id) },
                                onReveal: { state.revealInFinder(item.path) }
                            )
                            if item.id != filteredItems.last?.id {
                                Divider().overlay(colors.border)
                            }
                        }
                    }
                }
            }
        } else {
            VStack(spacing: SCSpacing.gutterSm) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.largeTitle)
                    .foregroundStyle(colors.pastelMint)
                Text("System is clean")
                    .font(SCTypography.titleMd)
                    .foregroundStyle(colors.textPrimary)
                Text("Click Auto Scan to inspect macOS caches and build artifacts.")
                    .font(SCTypography.bodySm)
                    .foregroundStyle(colors.textMuted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct CacheItemRow: View {
    let item: JunkItem
    let onToggle: () -> Void
    let onReveal: () -> Void

    @Environment(\.scColors) private var colors
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: SCSpacing.gutterSm) {
            Toggle("", isOn: Binding(get: { item.isSelected }, set: { _ in onToggle() }))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .accessibilityLabel("Select \(item.name)")

            Image(systemName: item.category.systemImage)
                .font(.system(size: 14))
                .foregroundStyle(colors.textMuted)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SCSpacing.gutterSm) {
                    Text(item.name)
                        .font(SCTypography.labelLg)
                        .foregroundStyle(colors.textPrimary)
                        .lineLimit(1)
                    SafetyTierBadge(tier: item.safetyTier)
                    Text(item.category.rawValue)
                        .font(SCTypography.labelSm)
                        .foregroundStyle(colors.textMuted)
                }

                Text(item.path.path)
                    .font(SCTypography.monoSm)
                    .foregroundStyle(colors.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: SCSpacing.gutterSm)

            VStack(alignment: .trailing, spacing: 2) {
                Text(ByteFormatting.string(item.sizeBytes))
                    .font(SCTypography.labelLg)
                    .monospacedDigit()
                    .foregroundStyle(colors.textPrimary)
                Text("\(item.fileCount) files")
                    .font(SCTypography.labelSm)
                    .monospacedDigit()
                    .foregroundStyle(colors.textMuted)
            }
            .frame(minWidth: 78, alignment: .trailing)

            Button(action: onReveal) {
                Image(systemName: "folder")
                    .font(.system(size: 13))
            }
            .buttonStyle(SCCircularIconButtonStyle(size: 30, fill: colors.cardElevated, bordered: false))
            .help("Reveal in Finder")
        }
        .padding(.vertical, 10)
        .padding(.horizontal, SCSpacing.gutterXs)
        .background(isHovered ? colors.cardElevated.opacity(0.5) : Color.clear, in: RoundedRectangle(cornerRadius: SCRadius.md, style: .continuous))
        .onHover { isHovered = $0 }
    }
}

private struct DryRunPreviewSheet: View {
    @Bindable var state: AppState
    @Environment(\.scColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: SCSpacing.gutterMd) {
            HStack {
                Label("Dry Run Simulation (No Files Deleted)", systemImage: "eye")
                    .font(SCTypography.titleMd)
                    .foregroundStyle(colors.textPrimary)
                Spacer()
                Button("Close") {
                    state.showDryRunSheet = false
                }
                .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
            }

            if let result = state.dryRunPreviewResult {
                BentoCard(isInset: true) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Estimated reclaimable: \(ByteFormatting.string(result.freedBytes))")
                                .font(SCTypography.labelLg)
                                .foregroundStyle(colors.onPositiveBg)
                            Text("\(result.removedItemCount) items (\(result.removedFileCount) files) passed SafetyGuard validation.")
                                .font(SCTypography.labelSm)
                                .foregroundStyle(colors.textMuted)
                        }
                        Spacer()
                        if !result.failures.isEmpty {
                            StatusPill(text: "\(result.failures.count) blocked", kind: .negative)
                        }
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(state.dryRunPreviewItems) { item in
                        HStack {
                            SafetyTierBadge(tier: item.safetyTier)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.name)
                                    .font(SCTypography.labelSm)
                                    .foregroundStyle(colors.textPrimary)
                                Text(item.path.path)
                                    .font(SCTypography.monoSm)
                                    .foregroundStyle(colors.textMuted)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Text(ByteFormatting.string(item.sizeBytes))
                                .font(SCTypography.labelSm)
                                .monospacedDigit()
                                .foregroundStyle(colors.textPrimary)
                        }
                        .padding(.vertical, 4)
                        Divider().overlay(colors.border)
                    }
                }
            }

            HStack {
                Text("No files have been modified during this dry run.")
                    .font(SCTypography.labelSm)
                    .foregroundStyle(colors.textMuted)
                Spacer()
                Button("Cancel") {
                    state.showDryRunSheet = false
                }
                .buttonStyle(SCButtonStyle(variant: .secondary))

                Button("Proceed to Clean") {
                    state.showDryRunSheet = false
                    Task { await state.cleanSelected(dryRun: false) }
                }
                .buttonStyle(SCButtonStyle(variant: .heroPrimary))
                .disabled(state.dryRunPreviewItems.isEmpty)
            }
        }
        .padding(SCSpacing.gutterLg)
        .frame(width: 560, height: 420)
        .background(colors.shell)
    }
}
