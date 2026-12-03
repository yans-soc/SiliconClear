import Foundation

public struct LargeFileEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let path: URL
    public let folderName: String
    public let sizeBytes: UInt64
    public let modifiedAt: Date

    public init(id: String, name: String, path: URL, folderName: String, sizeBytes: UInt64, modifiedAt: Date) {
        self.id = id
        self.name = name
        self.path = path
        self.folderName = folderName
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
    }
}

public final class StorageAnalyzer: @unchecked Sendable {
    private let fileManager: FileManager
    private let homeDirectory: URL
    private let safetyGuard: SafetyGuard

    public init(
        fileManager: FileManager = .default,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        safetyGuard: SafetyGuard = SafetyGuard()
    ) {
        self.fileManager = fileManager
        self.homeDirectory = homeDirectory
        self.safetyGuard = safetyGuard
    }

    /// Scans user-owned local directories broadly for large files (>= 100 MB) in Review-Only mode,
    /// strictly skipping macOS system directories, iCloud Drive, Photos Library, Keychains, .ssh, and protected Apple data.
    public func findLargeFiles(minimumBytes: UInt64 = 100 * 1024 * 1024, limit: Int = 60) -> [LargeFileEntry] {
        let excludedTopLevel: Set<String> = [
            "Library",
            ".Trash",
            ".ssh",
            ".gnupg",
            "Applications"
        ]
        let excludedPathFragments: [String] = [
            "Mobile Documents",
            "CloudStorage",
            ".photoslibrary",
            "Keychains",
            ".git/objects",
            "node_modules",
            ".venv",
            "DerivedData"
        ]

        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isPackageKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]

        guard let topChildren = try? fileManager.contentsOfDirectory(
            at: homeDirectory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var found: [LargeFileEntry] = []

        for root in topChildren {
            let rootName = root.lastPathComponent
            if excludedTopLevel.contains(rootName) { continue }
            guard let rootVals = try? root.resourceValues(forKeys: keys) else { continue }
            if rootVals.isSymbolicLink == true { continue }

            if rootVals.isRegularFile == true {
                let size = UInt64(rootVals.totalFileAllocatedSize ?? rootVals.fileAllocatedSize ?? rootVals.fileSize ?? 0)
                if size >= minimumBytes {
                    found.append(
                        LargeFileEntry(
                            id: root.path,
                            name: rootName,
                            path: root,
                            folderName: "Home",
                            sizeBytes: size,
                            modifiedAt: rootVals.contentModificationDate ?? .distantPast
                        )
                    )
                }
                continue
            }

            guard rootVals.isDirectory == true, rootVals.isPackage != true else { continue }

            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else {
                continue
            }

            for case let fileURL as URL in enumerator {
                let path = fileURL.path
                if excludedPathFragments.contains(where: { path.localizedCaseInsensitiveContains($0) }) {
                    enumerator.skipDescendants()
                    continue
                }
                guard let vals = try? fileURL.resourceValues(forKeys: keys) else { continue }
                if vals.isSymbolicLink == true {
                    enumerator.skipDescendants()
                    continue
                }
                guard vals.isRegularFile == true else { continue }
                let size = UInt64(vals.totalFileAllocatedSize ?? vals.fileAllocatedSize ?? vals.fileSize ?? 0)
                guard size >= minimumBytes else { continue }

                found.append(
                    LargeFileEntry(
                        id: path,
                        name: fileURL.lastPathComponent,
                        path: fileURL,
                        folderName: rootName,
                        sizeBytes: size,
                        modifiedAt: vals.contentModificationDate ?? .distantPast
                    )
                )
            }
        }

        return found.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(limit).map { $0 }
    }
}
