import Foundation

public final class JunkCleaner: @unchecked Sendable {
    private let fileManager: FileManager
    private let safetyGuard: SafetyGuard

    public init(fileManager: FileManager = .default, safetyGuard: SafetyGuard = SafetyGuard()) {
        self.fileManager = fileManager
        self.safetyGuard = safetyGuard
    }

    public func clean(
        items: [JunkItem],
        dryRun: Bool = false,
        moveToTrashWhenSupported: Bool = false
    ) -> CleanResult {
        var freedBytes: UInt64 = 0
        var removedItems = 0
        var removedFiles = 0
        var failures: [CleanFailure] = []
        let diskBefore = dryRun ? 0 : DiskStats.currentBootVolumeSnapshot().importantAvailableBytes

        for item in items {
            // Re-validate immediately before operation (guards against TOCTOU / symlink replacement after scan)
            let decision = safetyGuard.validateDeletionTarget(item.path)
            guard decision.allowed else {
                failures.append(CleanFailure(path: item.path.path, reason: decision.reason))
                continue
            }

            guard fileManager.fileExists(atPath: item.path.path) else {
                failures.append(CleanFailure(path: item.path.path, reason: "File sudah tidak ada sebelum pembersihan."))
                continue
            }

            let actualSize = measureActualSize(item.path) ?? item.sizeBytes

            if dryRun {
                freedBytes += actualSize
                removedItems += 1
                removedFiles += item.fileCount
                continue
            }

            // Second TOCTOU check immediately before deletion (after size measurement)
            let preDeleteDecision = safetyGuard.validateDeletionTarget(item.path)
            guard preDeleteDecision.allowed else {
                failures.append(CleanFailure(path: item.path.path, reason: preDeleteDecision.reason))
                continue
            }

            do {
                if moveToTrashWhenSupported && item.canMoveToTrash {
                    try fileManager.trashItem(at: item.path, resultingItemURL: nil)
                } else {
                    try fileManager.removeItem(at: item.path)
                }
                freedBytes += actualSize
                removedItems += 1
                removedFiles += item.fileCount
            } catch {
                failures.append(CleanFailure(path: item.path.path, reason: error.localizedDescription))
            }
        }

        let diskAfter = dryRun ? 0 : DiskStats.currentBootVolumeSnapshot().importantAvailableBytes
        let diskDelta: Int64? = dryRun ? nil : ByteMath.signedDelta(after: diskAfter, before: diskBefore)

        return CleanResult(
            timestamp: Date(),
            freedBytes: freedBytes,
            diskDeltaBytes: diskDelta,
            removedItemCount: removedItems,
            removedFileCount: removedFiles,
            dryRun: dryRun,
            failures: failures
        )
    }

    private func measureActualSize(_ url: URL) -> UInt64? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let vals = try? url.resourceValues(forKeys: keys), vals.isSymbolicLink != true else { return nil }
        if vals.isRegularFile == true {
            return UInt64(vals.totalFileAllocatedSize ?? vals.fileAllocatedSize ?? vals.fileSize ?? 0)
        }
        guard vals.isDirectory == true,
              let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) else {
            return nil
        }
        var total: UInt64 = 0
        for case let child as URL in enumerator {
            guard let cv = try? child.resourceValues(forKeys: keys), cv.isSymbolicLink != true else {
                enumerator.skipDescendants()
                continue
            }
            if cv.isRegularFile == true {
                total += UInt64(cv.totalFileAllocatedSize ?? cv.fileAllocatedSize ?? cv.fileSize ?? 0)
            }
        }
        return total
    }
}
