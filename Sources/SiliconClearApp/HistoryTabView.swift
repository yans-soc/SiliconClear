import SiliconClearCore
import SwiftUI

struct HistoryTabView: View {
    @Bindable var state: AppState
    @Environment(\.scColors) private var colors

    private var totalFreedBytes: UInt64 {
        state.activityHistory.reduce(0) { ByteMath.saturatingAdd($0, $1.bytesFreed) }
    }

    private var filteredEntries: [ActivityEntry] {
        let query = state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return state.activityHistory }
        return state.activityHistory.filter {
            $0.kind.localizedCaseInsensitiveContains(query)
                || $0.summary.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SCSpacing.gutterMd) {
                HStack(alignment: .center, spacing: SCSpacing.gutterMd) {
                    Text("Cleaning History")
                        .font(SCTypography.headlineLg)
                        .tracking(-0.4)
                        .foregroundStyle(colors.textPrimary)
                    Spacer()
                    Button("Clear History") {
                        state.clearActivityHistory()
                    }
                    .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
                    .disabled(state.activityHistory.isEmpty)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: SCSpacing.gutterMd),
                        GridItem(.flexible(), spacing: SCSpacing.gutterMd)
                    ],
                    spacing: SCSpacing.gutterMd
                ) {
                    PastelStatusCard(
                        title: "Total Reclaimed",
                        value: ByteFormatting.string(totalFreedBytes),
                        badgeText: "Recorded",
                        badgeKind: .positive,
                        subtitle: "Cumulative verified freed bytes",
                        headerColor: colors.pastelMint,
                        onHeaderColor: colors.onPastelMint
                    )
                    PastelStatusCard(
                        title: "Logged Events",
                        value: "\(state.activityHistory.count)",
                        badgeText: "Max 50",
                        badgeKind: .neutral,
                        subtitle: "Persisted locally via SettingsStore",
                        headerColor: colors.pastelBlue,
                        onHeaderColor: colors.onPastelBlue
                    )
                }

                BentoCard {
                    HStack {
                        Text("Activity Log")
                            .font(SCTypography.titleMd)
                            .foregroundStyle(colors.textPrimary)
                        Spacer()
                        Text("\(filteredEntries.count) entries")
                            .font(SCTypography.labelSm)
                            .monospacedDigit()
                            .foregroundStyle(colors.textMuted)
                    }

                    Divider().overlay(colors.border)

                    if filteredEntries.isEmpty {
                        Text("No cleaning or purge history recorded yet.")
                            .font(SCTypography.bodySm)
                            .foregroundStyle(colors.textMuted)
                            .padding(.vertical, SCSpacing.gutterMd)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(filteredEntries) { entry in
                                HStack(spacing: SCSpacing.gutterSm) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: SCSpacing.gutterSm) {
                                            StatusPill(text: entry.kind, kind: .positive)
                                            Text(entry.summary)
                                                .font(SCTypography.labelLg)
                                                .foregroundStyle(colors.textPrimary)
                                                .lineLimit(1)
                                        }
                                        Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                                            .font(SCTypography.labelSm)
                                            .foregroundStyle(colors.textMuted)
                                    }
                                    Spacer()
                                    Text(ByteFormatting.string(entry.bytesFreed))
                                        .font(SCTypography.labelLg)
                                        .monospacedDigit()
                                        .foregroundStyle(colors.onPositiveBg)
                                }
                                .padding(.vertical, 9)

                                if entry.id != filteredEntries.last?.id {
                                    Divider().overlay(colors.border)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.bottom, SCSpacing.gutterXs)
        }
    }
}
