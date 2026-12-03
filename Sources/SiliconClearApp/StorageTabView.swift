import SiliconClearCore
import SwiftUI

struct StorageTabView: View {
    @Bindable var state: AppState
    @State private var pendingTrashFile: LargeFileEntry?
    @State private var pendingPermanentDeleteFile: LargeFileEntry?
    @Environment(\.scColors) private var colors

    private var filteredFiles: [LargeFileEntry] {
        let query = state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return state.largeFiles }
        return state.largeFiles.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.folderName.localizedCaseInsensitiveContains(query)
                || $0.path.path.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        let disk = state.diskSnapshot
        let usedPct = Int((disk.usedRatio * 100).rounded())

        ScrollView {
            VStack(alignment: .leading, spacing: SCSpacing.gutterMd) {
                HStack(alignment: .center, spacing: SCSpacing.gutterMd) {
                    Text("Storage Analyzer")
                        .font(SCTypography.headlineLg)
                        .tracking(-0.4)
                        .foregroundStyle(colors.textPrimary)
                    Spacer()
                    Button {
                        Task { await state.scanLargeFiles() }
                    } label: {
                        if state.isScanningLargeFiles {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("Scanning...")
                            }
                        } else {
                            Label("Scan Large Files", systemImage: "magnifyingglass")
                        }
                    }
                    .buttonStyle(SCButtonStyle(variant: .heroPrimary, compact: true))
                    .disabled(state.isScanningLargeFiles)
                }

                // 3 Pastel Storage Summary Cards
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: SCSpacing.gutterMd), count: 3),
                    spacing: SCSpacing.gutterMd
                ) {
                    PastelStatusCard(
                        title: "Available Space",
                        value: ByteFormatting.string(disk.importantAvailableBytes),
                        badgeText: disk.volumeName,
                        badgeKind: .positive,
                        subtitle: "APFS important usage capacity",
                        headerColor: colors.pastelMint,
                        onHeaderColor: colors.onPastelMint
                    )
                    PastelStatusCard(
                        title: "Used Storage",
                        value: ByteFormatting.string(disk.usedBytes),
                        badgeText: "\(usedPct)% used",
                        badgeKind: disk.usedRatio > 0.85 ? .negative : .positive,
                        subtitle: "Total: \(ByteFormatting.string(disk.totalBytes))",
                        headerColor: colors.pastelBlue,
                        onHeaderColor: colors.onPastelBlue
                    )
                    PastelStatusCard(
                        title: "Large Files Found",
                        value: "\(state.largeFiles.count)",
                        badgeText: "Review Only",
                        badgeKind: .neutral,
                        subtitle: "Files >= 100 MB in user folders",
                        headerColor: colors.pastelPeach,
                        onHeaderColor: colors.onPastelPeach
                    )
                }

                // Volume Bar Card
                BentoCard {
                    HStack {
                        Text("\(disk.volumeName) Usage")
                            .font(SCTypography.titleMd)
                            .foregroundStyle(colors.textPrimary)
                        Spacer()
                        Text("\(usedPct)% Used")
                            .font(SCTypography.labelLg)
                            .monospacedDigit()
                            .foregroundStyle(colors.textPrimary)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(colors.cardElevated)
                            Capsule()
                                .fill(disk.usedRatio > 0.85 ? colors.pastelPeach : colors.chartBlue)
                                .frame(width: max(0, geo.size.width * disk.usedRatio))
                        }
                    }
                    .frame(height: 10)
                }

                // Large Files Table Card
                BentoCard {
                    HStack {
                        Text("Large Files (>= 100 MB)")
                            .font(SCTypography.titleMd)
                            .foregroundStyle(colors.textPrimary)
                        Spacer()
                        Text("\(filteredFiles.count) listed")
                            .font(SCTypography.labelSm)
                            .monospacedDigit()
                            .foregroundStyle(colors.textMuted)
                    }

                    Divider().overlay(colors.border)

                    if state.isScanningLargeFiles && state.largeFiles.isEmpty {
                        HStack(spacing: SCSpacing.gutterSm) {
                            ProgressView().controlSize(.small)
                            Text("Scanning Downloads, Desktop, Documents, and Movies...")
                                .font(SCTypography.bodySm)
                                .foregroundStyle(colors.textMuted)
                        }
                        .padding(.vertical, SCSpacing.gutterSm)
                    } else if filteredFiles.isEmpty {
                        Text("No files >= 100 MB listed yet. Click Scan Large Files to inspect.")
                            .font(SCTypography.bodySm)
                            .foregroundStyle(colors.textMuted)
                            .padding(.vertical, SCSpacing.gutterSm)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(filteredFiles) { file in
                                HStack(spacing: SCSpacing.gutterSm) {
                                    Image(systemName: "doc.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(colors.chartBlue)
                                        .frame(width: 20)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: SCSpacing.gutterSm) {
                                            Text(file.name)
                                                .font(SCTypography.labelLg)
                                                .foregroundStyle(colors.textPrimary)
                                                .lineLimit(1)
                                            StatusPill(text: file.folderName, kind: .neutral)
                                        }
                                        Text(file.path.path)
                                            .font(SCTypography.monoSm)
                                            .foregroundStyle(colors.textMuted)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer()

                                    Text(ByteFormatting.string(file.sizeBytes))
                                        .font(SCTypography.labelLg)
                                        .monospacedDigit()
                                        .foregroundStyle(colors.textPrimary)

                                    Button {
                                        state.revealInFinder(file.path)
                                    } label: {
                                        Image(systemName: "folder")
                                            .font(.system(size: 13))
                                    }
                                    .buttonStyle(SCCircularIconButtonStyle(size: 30, fill: colors.cardElevated, bordered: false))
                                    .help("Reveal in Finder")

                                    Button("Trash") {
                                        pendingTrashFile = file
                                    }
                                    .buttonStyle(SCButtonStyle(variant: .secondary, compact: true))
                                    .help("Pindahkan file ke macOS Trash")

                                    Button("Delete") {
                                        pendingPermanentDeleteFile = file
                                    }
                                    .buttonStyle(SCButtonStyle(variant: .danger, compact: true))
                                    .help("Hapus file secara permanen (tidak masuk Trash)")
                                }
                                .padding(.vertical, 9)

                                if file.id != filteredFiles.last?.id {
                                    Divider().overlay(colors.border)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.bottom, SCSpacing.gutterXs)
        }
        .alert("Pindahkan ke Trash?", isPresented: Binding(
            get: { pendingTrashFile != nil },
            set: { if !$0 { pendingTrashFile = nil } }
        )) {
            Button("Batal", role: .cancel) { pendingTrashFile = nil }
            Button("Pindahkan ke Trash", role: .destructive) {
                if let file = pendingTrashFile {
                    state.trashLargeFile(file)
                }
                pendingTrashFile = nil
            }
        } message: {
            if let file = pendingTrashFile {
                Text("File \"\(file.name)\" (\(ByteFormatting.string(file.sizeBytes))) akan dipindahkan ke macOS Trash.")
            }
        }
        .alert("Hapus Permanen?", isPresented: Binding(
            get: { pendingPermanentDeleteFile != nil },
            set: { if !$0 { pendingPermanentDeleteFile = nil } }
        )) {
            Button("Batal", role: .cancel) { pendingPermanentDeleteFile = nil }
            Button("Hapus Permanen", role: .destructive) {
                if let file = pendingPermanentDeleteFile {
                    state.permanentlyDeleteLargeFile(file)
                }
                pendingPermanentDeleteFile = nil
            }
        } message: {
            if let file = pendingPermanentDeleteFile {
                Text("File \"\(file.name)\" (\(ByteFormatting.string(file.sizeBytes))) akan dihapus secara permanen dan tidak dapat dikembalikan dari Trash.\n\n\(file.path.path)")
            }
        }
    }
}
