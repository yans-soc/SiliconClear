import Darwin
import Foundation

public enum DiskStats {
    public static func currentBootVolumeSnapshot() -> DiskSnapshot {
        let targetURL = FileManager.default.homeDirectoryForCurrentUser
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]

        let values = try? targetURL.resourceValues(forKeys: keys)
        let name = values?.volumeName ?? "Macintosh HD"
        var total = UInt64(max(0, values?.volumeTotalCapacity ?? 0))
        var available = UInt64(max(0, values?.volumeAvailableCapacity ?? 0))
        var important = UInt64(max(0, values?.volumeAvailableCapacityForImportantUsage ?? 0))

        // Fallback via POSIX statfs if URLResourceValues omits capacity in restricted environments
        if total == 0 || available == 0 {
            var fs = statfs()
            if statfs(targetURL.path, &fs) == 0 {
                let blockSize = UInt64(fs.f_bsize)
                if total == 0 {
                    total = UInt64(fs.f_blocks) * blockSize
                }
                if available == 0 {
                    available = UInt64(fs.f_bavail) * blockSize
                }
            }
        }

        if important == 0 {
            important = available
        }

        return DiskSnapshot(
            volumeName: name,
            totalBytes: total,
            availableBytes: available,
            importantAvailableBytes: important
        )
    }
}
