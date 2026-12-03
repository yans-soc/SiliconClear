import CoreGraphics
import Foundation

public enum MemoryPressureLevel: String, Sendable, Codable, CaseIterable {
    case normal
    case warning
    case critical
    case unknown

    public var label: String {
        switch self {
        case .normal: return "Normal"
        case .warning: return "Warning"
        case .critical: return "Critical"
        case .unknown: return "Unknown"
        }
    }
}

public struct ProcessMemoryInfo: Identifiable, Sendable, Equatable {
    public let pid: Int32
    public let name: String
    public let bundleIdentifier: String?
    public let footprintBytes: UInt64
    public let isUserApp: Bool

    public var id: Int32 { pid }

    public init(
        pid: Int32,
        name: String,
        bundleIdentifier: String?,
        footprintBytes: UInt64,
        isUserApp: Bool
    ) {
        self.pid = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.footprintBytes = footprintBytes
        self.isUserApp = isUserApp
    }
}

public struct MemorySnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let chipName: String
    public let totalBytes: UInt64
    public let activeBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let inactiveBytes: UInt64
    public let purgeableBytes: UInt64
    public let cachedFilesBytes: UInt64
    public let freeBytes: UInt64
    public let swapTotalBytes: UInt64
    public let swapUsedBytes: UInt64
    public let pressureLevel: MemoryPressureLevel
    public let pageSize: UInt64

    public var appUsedBytes: UInt64 {
        ByteMath.saturatingAdd(ByteMath.saturatingAdd(activeBytes, wiredBytes), compressedBytes)
    }

    public var reclaimableEstimateBytes: UInt64 {
        ByteMath.saturatingAdd(purgeableBytes, inactiveBytes)
    }

    public var usedRatio: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, Double(appUsedBytes) / Double(totalBytes))
    }

    public var memoryUsedPercent: Int {
        Int((usedRatio * 100.0).rounded())
    }

    public var swapUsedRatio: Double {
        guard swapTotalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(swapUsedBytes) / Double(swapTotalBytes)))
    }

    public var swapUsedPercent: Int {
        Int((swapUsedRatio * 100.0).rounded())
    }

    /// Fractions of total RAM for the segmented bar (active, wired, compressed, cached).
    /// Applied cumulatively and clamped so the segments never exceed 100% even when the
    /// kernel counters transiently over-report relative to `hw.memsize`.
    public var barSegmentFractions: [Double] {
        guard totalBytes > 0 else { return [0, 0, 0, 0] }
        let total = Double(totalBytes)
        var remaining = 1.0
        return [activeBytes, wiredBytes, compressedBytes, inactiveBytes].map { value in
            let fraction = min(remaining, max(0, Double(value) / total))
            remaining -= fraction
            return fraction
        }
    }

    public init(
        timestamp: Date = Date(),
        chipName: String,
        totalBytes: UInt64,
        activeBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        inactiveBytes: UInt64,
        purgeableBytes: UInt64,
        cachedFilesBytes: UInt64,
        freeBytes: UInt64,
        swapTotalBytes: UInt64,
        swapUsedBytes: UInt64,
        pressureLevel: MemoryPressureLevel,
        pageSize: UInt64
    ) {
        self.timestamp = timestamp
        self.chipName = chipName
        self.totalBytes = totalBytes
        self.activeBytes = activeBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.inactiveBytes = inactiveBytes
        self.purgeableBytes = purgeableBytes
        self.cachedFilesBytes = cachedFilesBytes
        self.freeBytes = freeBytes
        self.swapTotalBytes = swapTotalBytes
        self.swapUsedBytes = swapUsedBytes
        self.pressureLevel = pressureLevel
        self.pageSize = pageSize
    }

    /// Builds a snapshot from raw Mach VM page counters. Pure and hardware-independent so the
    /// math can be validated with fixtures for any RAM capacity / page size.
    public static func fromPageCounts(
        _ counts: VMPageCounts,
        pageSize: UInt64,
        totalBytes: UInt64,
        chipName: String,
        swapTotalBytes: UInt64,
        swapUsedBytes: UInt64,
        pressureLevel: MemoryPressureLevel,
        timestamp: Date = Date()
    ) -> MemorySnapshot {
        func bytes(_ pages: UInt64) -> UInt64 { ByteMath.saturatingMultiply(pages, pageSize) }
        return MemorySnapshot(
            timestamp: timestamp,
            chipName: chipName,
            totalBytes: totalBytes,
            activeBytes: bytes(counts.active),
            wiredBytes: bytes(counts.wired),
            compressedBytes: bytes(counts.compressed),
            inactiveBytes: bytes(counts.inactive),
            purgeableBytes: bytes(counts.purgeable),
            cachedFilesBytes: bytes(counts.external),
            freeBytes: bytes(counts.free),
            swapTotalBytes: swapTotalBytes,
            swapUsedBytes: swapUsedBytes,
            pressureLevel: pressureLevel,
            pageSize: pageSize
        )
    }
}

/// Raw page counters from `host_statistics64(HOST_VM_INFO64)`, widened to UInt64.
public struct VMPageCounts: Sendable, Equatable {
    public var active: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var inactive: UInt64
    public var purgeable: UInt64
    public var external: UInt64
    public var free: UInt64

    public init(
        active: UInt64 = 0,
        wired: UInt64 = 0,
        compressed: UInt64 = 0,
        inactive: UInt64 = 0,
        purgeable: UInt64 = 0,
        external: UInt64 = 0,
        free: UInt64 = 0
    ) {
        self.active = active
        self.wired = wired
        self.compressed = compressed
        self.inactive = inactive
        self.purgeable = purgeable
        self.external = external
        self.free = free
    }
}

public enum ByteMath {
    public static func saturatingMultiply(_ a: UInt64, _ b: UInt64) -> UInt64 {
        let (value, overflow) = a.multipliedReportingOverflow(by: b)
        return overflow ? .max : value
    }

    public static func saturatingAdd(_ a: UInt64, _ b: UInt64) -> UInt64 {
        let (value, overflow) = a.addingReportingOverflow(b)
        return overflow ? .max : value
    }

    /// Signed difference `after - before` that never traps, clamped to Int64 range.
    public static func signedDelta(after: UInt64, before: UInt64) -> Int64 {
        if after >= before {
            return Int64(clamping: after - before)
        }
        let magnitude = before - after
        return magnitude > UInt64(Int64.max) ? Int64.min : -Int64(magnitude)
    }
}

public struct DiskSnapshot: Sendable, Equatable {
    public let volumeName: String
    public let totalBytes: UInt64
    public let availableBytes: UInt64
    public let importantAvailableBytes: UInt64

    public var usedBytes: UInt64 {
        totalBytes >= availableBytes ? totalBytes - availableBytes : 0
    }

    public var usedRatio: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, Double(usedBytes) / Double(totalBytes))
    }

    public init(volumeName: String, totalBytes: UInt64, availableBytes: UInt64, importantAvailableBytes: UInt64) {
        self.volumeName = volumeName
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.importantAvailableBytes = importantAvailableBytes
    }
}

public enum SafetyTier: String, Sendable, Codable, CaseIterable, Comparable {
    case safe
    case caution
    case review

    public var rank: Int {
        switch self {
        case .safe: return 0
        case .caution: return 1
        case .review: return 2
        }
    }

    public static func < (lhs: SafetyTier, rhs: SafetyTier) -> Bool {
        lhs.rank < rhs.rank
    }

    public var label: String {
        switch self {
        case .safe: return "Aman (Auto-Clear)"
        case .caution: return "Hati-hati (App Aktif)"
        case .review: return "Perlu Review"
        }
    }
}

public enum JunkCategory: String, Sendable, Codable, CaseIterable {
    case appCaches = "App Caches"
    case browserCaches = "Browser Caches"
    case developerJunk = "Developer & Build"
    case logsAndDiagnostics = "Logs & Diagnostics"
    case tempFiles = "Temporary Files"
    case trash = "Trash"
    case largeDownloads = "Large Old Downloads"

    public var systemImage: String {
        switch self {
        case .appCaches: return "square.stack.3d.up"
        case .browserCaches: return "globe"
        case .developerJunk: return "hammer"
        case .logsAndDiagnostics: return "doc.text.magnifyingglass"
        case .tempFiles: return "clock.arrow.circlepath"
        case .trash: return "trash"
        case .largeDownloads: return "arrow.down.circle"
        }
    }
}

public struct JunkItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let path: URL
    public let category: JunkCategory
    public let safetyTier: SafetyTier
    public let sizeBytes: UInt64
    public let fileCount: Int
    public let reason: String
    public let runningAppName: String?
    public let canMoveToTrash: Bool
    public var isSelected: Bool

    public var isAutoClearEligible: Bool {
        safetyTier == .safe && runningAppName == nil
    }

    public init(
        id: String,
        name: String,
        path: URL,
        category: JunkCategory,
        safetyTier: SafetyTier,
        sizeBytes: UInt64,
        fileCount: Int,
        reason: String,
        runningAppName: String? = nil,
        canMoveToTrash: Bool = true,
        isSelected: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.category = category
        self.safetyTier = safetyTier
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.reason = reason
        self.runningAppName = runningAppName
        self.canMoveToTrash = canMoveToTrash
        self.isSelected = isSelected ?? (safetyTier == .safe && runningAppName == nil)
    }
}

public struct ScanReport: Sendable, Equatable {
    public let scannedAt: Date
    public let durationMs: Int
    public let items: [JunkItem]

    public var totalReclaimableBytes: UInt64 {
        items.reduce(0) { ByteMath.saturatingAdd($0, $1.sizeBytes) }
    }

    public var safeReclaimableBytes: UInt64 {
        items.filter(\.isAutoClearEligible).reduce(0) { ByteMath.saturatingAdd($0, $1.sizeBytes) }
    }

    public var selectedBytes: UInt64 {
        items.filter(\.isSelected).reduce(0) { ByteMath.saturatingAdd($0, $1.sizeBytes) }
    }

    public init(scannedAt: Date = Date(), durationMs: Int, items: [JunkItem]) {
        self.scannedAt = scannedAt
        self.durationMs = durationMs
        self.items = items
    }
}

public struct CleanFailure: Sendable, Equatable {
    public let path: String
    public let reason: String

    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}

public struct CleanResult: Sendable, Equatable {
    public let timestamp: Date
    public let freedBytes: UInt64
    public let diskDeltaBytes: Int64?
    public let removedItemCount: Int
    public let removedFileCount: Int
    public let dryRun: Bool
    public let failures: [CleanFailure]

    public init(
        timestamp: Date = Date(),
        freedBytes: UInt64,
        diskDeltaBytes: Int64? = nil,
        removedItemCount: Int,
        removedFileCount: Int,
        dryRun: Bool,
        failures: [CleanFailure] = []
    ) {
        self.timestamp = timestamp
        self.freedBytes = freedBytes
        self.diskDeltaBytes = diskDeltaBytes
        self.removedItemCount = removedItemCount
        self.removedFileCount = removedFilesOrCount(removedFileCount)
        self.dryRun = dryRun
        self.failures = failures
    }
}

private func removedFilesOrCount(_ count: Int) -> Int { count }

/// Result of relieving unused cached heap pages in SiliconClear's own libmalloc zones
/// via `malloc_zone_pressure_relief(nil, 0)`.
///
/// Scope: strictly internal to the SiliconClear process. It cannot inspect, reclaim, or free
/// memory belonging to other applications or the macOS kernel.
public struct AllocatorReliefReport: Sendable, Equatable {
    public let allocatorReturnedBytes: UInt64
    public let processFootprintBeforeBytes: UInt64
    public let processFootprintAfterBytes: UInt64
    public let cpuDurationMicroseconds: UInt64

    public var footprintDeltaBytes: Int64 {
        ByteMath.signedDelta(after: processFootprintAfterBytes, before: processFootprintBeforeBytes)
    }

    public init(
        allocatorReturnedBytes: UInt64,
        processFootprintBeforeBytes: UInt64,
        processFootprintAfterBytes: UInt64,
        cpuDurationMicroseconds: UInt64
    ) {
        self.allocatorReturnedBytes = allocatorReturnedBytes
        self.processFootprintBeforeBytes = processFootprintBeforeBytes
        self.processFootprintAfterBytes = processFootprintAfterBytes
        self.cpuDurationMicroseconds = cpuDurationMicroseconds
    }
}

public struct PurgeResult: Sendable, Equatable {
    public let succeeded: Bool
    public let method: String
    public let beforeReclaimableBytes: UInt64
    public let afterReclaimableBytes: UInt64
    public let beforeFreeBytes: UInt64
    public let afterFreeBytes: UInt64
    public let allocatorRelief: AllocatorReliefReport?
    public let message: String

    public var deltaFreeBytes: Int64 {
        ByteMath.signedDelta(after: afterFreeBytes, before: beforeFreeBytes)
    }

    public init(
        succeeded: Bool,
        method: String,
        beforeReclaimableBytes: UInt64,
        afterReclaimableBytes: UInt64,
        beforeFreeBytes: UInt64,
        afterFreeBytes: UInt64,
        allocatorRelief: AllocatorReliefReport? = nil,
        message: String
    ) {
        self.succeeded = succeeded
        self.method = method
        self.beforeReclaimableBytes = beforeReclaimableBytes
        self.afterReclaimableBytes = afterReclaimableBytes
        self.beforeFreeBytes = beforeFreeBytes
        self.afterFreeBytes = afterFreeBytes
        self.allocatorRelief = allocatorRelief
        self.message = message
    }
}

public struct ActivityEntry: Identifiable, Sendable, Codable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let kind: String
    public let summary: String
    public let bytesFreed: UInt64

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        kind: String,
        summary: String,
        bytesFreed: UInt64
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.summary = summary
        self.bytesFreed = bytesFreed
    }
}

public enum ByteFormatting {
    public static func string(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }

    public static func memoryString(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .memory
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }

    public static func exactMemoryString(_ bytes: UInt64) -> String {
        if bytes == 0 { return "0 B" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        formatter.countStyle = .memory
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }
}

/// Pure, hardware-independent multi-display coordinate conversion, clamping, and fullscreen geometry.
public enum MultiDisplayGeometry {
    /// Converts an AppKit screen/window rect (bottom-left origin on primary display, Y up)
    /// into Quartz global display coordinates (top-left origin on primary display, Y down).
    public static func appKitToQuartzRect(_ appKitRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: appKitRect.origin.x,
            y: primaryScreenHeight - appKitRect.maxY,
            width: appKitRect.width,
            height: appKitRect.height
        )
    }

    /// Checks whether a Quartz-space window bounds (`CGWindowListCopyWindowInfo`) covers any
    /// connected display (`NSScreen.screens.map(\.frame)`), matching both origin and size per display.
    public static func doesQuartzWindowCoverScreen(
        windowBounds: CGRect,
        appKitScreenFrames: [CGRect],
        tolerance: CGFloat = 2
    ) -> Bool {
        guard let primaryHeight = appKitScreenFrames.first?.height, primaryHeight > 0 else {
            return false
        }
        for appKitFrame in appKitScreenFrames {
            let quartzScreen = appKitToQuartzRect(appKitFrame, primaryScreenHeight: primaryHeight)
            let matchesOrigin = abs(windowBounds.minX - quartzScreen.minX) <= tolerance
                && abs(windowBounds.minY - quartzScreen.minY) <= tolerance
            let matchesSize = windowBounds.width >= quartzScreen.width - tolerance
                && windowBounds.height >= quartzScreen.height - tolerance
            if matchesOrigin && matchesSize {
                return true
            }
        }
        return false
    }

    /// Computes corner anchor origin inside an AppKit `visibleFrame` (respecting Menu Bar & Dock).
    public static func cornerOrigin(
        panelSize: CGSize,
        visibleFrame: CGRect,
        corner: OverlayCorner,
        margin: CGFloat = 16
    ) -> CGPoint {
        switch corner {
        case .topRight:
            return CGPoint(x: visibleFrame.maxX - panelSize.width - margin, y: visibleFrame.maxY - panelSize.height - margin)
        case .topLeft:
            return CGPoint(x: visibleFrame.minX + margin, y: visibleFrame.maxY - panelSize.height - margin)
        case .bottomRight:
            return CGPoint(x: visibleFrame.maxX - panelSize.width - margin, y: visibleFrame.minY + margin)
        case .bottomLeft:
            return CGPoint(x: visibleFrame.minX + margin, y: visibleFrame.minY + margin)
        }
    }

    /// Ensures the entire overlay panel stays reachable inside a connected screen's `visibleFrame`
    /// after screen removal, resolution/Retina scaling changes, or partially off-screen drags.
    public static func clampedPanelOrigin(
        panelSize: CGSize,
        currentOrigin: CGPoint,
        visibleFrames: [CGRect],
        fallbackVisibleFrame: CGRect,
        margin: CGFloat = 12
    ) -> CGPoint {
        let panelRect = CGRect(origin: currentOrigin, size: panelSize)
        var bestFrame: CGRect?
        var bestArea: CGFloat = 0

        for vf in visibleFrames {
            if vf.contains(panelRect) {
                return currentOrigin
            }
            let inter = vf.intersection(panelRect)
            if !inter.isNull && !inter.isEmpty {
                let area = inter.width * inter.height
                if area > bestArea {
                    bestArea = area
                    bestFrame = vf
                }
            }
        }

        let target = bestFrame ?? fallbackVisibleFrame
        let minX = target.minX + margin
        let maxX = max(minX, target.maxX - panelSize.width - margin)
        let minY = target.minY + margin
        let maxY = max(minY, target.maxY - panelSize.height - margin)
        return CGPoint(
            x: min(max(currentOrigin.x, minX), maxX),
            y: min(max(currentOrigin.y, minY), maxY)
        )
    }
}
