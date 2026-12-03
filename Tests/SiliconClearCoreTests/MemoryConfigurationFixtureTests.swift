import Darwin
import Foundation
@testable import SiliconClearCore
import Testing

/// Software fixture validation of memory math across RAM capacities shipped on Apple Silicon
/// (M1 through current generations). These tests exercise calculation logic only; they are
/// NOT hardware tests and say nothing about physical compatibility with a given Mac.
@Suite("Memory configuration fixtures (software-only)")
struct MemoryConfigurationFixtureTests {
    static let gib: UInt64 = 1 << 30

    /// Capacities in GB that Apple Silicon Macs ship with, plus synthetic headroom values.
    static let capacitiesGB: [UInt64] = [8, 16, 18, 24, 32, 36, 48, 64, 96, 128, 192, 256, 512]
    /// 16 KB is the Apple Silicon kernel page today; 4 KB covers any future/alternate config.
    static let pageSizes: [UInt64] = [16_384, 4_096]

    struct Fixture: CustomTestStringConvertible, Sendable {
        let capacityGB: UInt64
        let pageSize: UInt64
        var testDescription: String { "\(capacityGB) GB @ \(pageSize / 1024) KB page" }
    }

    static let fixtures: [Fixture] = capacitiesGB.flatMap { gb in
        pageSizes.map { Fixture(capacityGB: gb, pageSize: $0) }
    }

    /// Distributes total pages into a realistic split (40/15/10/15/5/5/10 %).
    static func counts(totalPages: UInt64) -> VMPageCounts {
        let active = totalPages * 40 / 100
        let wired = totalPages * 15 / 100
        let compressed = totalPages * 10 / 100
        let inactive = totalPages * 15 / 100
        let purgeable = totalPages * 5 / 100
        let external = totalPages * 5 / 100
        let used = active + wired + compressed + inactive + purgeable + external
        return VMPageCounts(
            active: active,
            wired: wired,
            compressed: compressed,
            inactive: inactive,
            purgeable: purgeable,
            external: external,
            free: totalPages - used
        )
    }

    static func snapshot(_ f: Fixture, counts override: VMPageCounts? = nil) -> MemorySnapshot {
        let total = f.capacityGB * gib
        return MemorySnapshot.fromPageCounts(
            override ?? counts(totalPages: total / f.pageSize),
            pageSize: f.pageSize,
            totalBytes: total,
            chipName: "Fixture",
            swapTotalBytes: 2 * gib,
            swapUsedBytes: gib / 2,
            pressureLevel: .normal
        )
    }

    @Test("Page counts convert to exact bytes without overflow", arguments: fixtures)
    func exactByteConversion(_ f: Fixture) {
        let totalPages = f.capacityGB * Self.gib / f.pageSize
        let c = Self.counts(totalPages: totalPages)
        let s = Self.snapshot(f)

        #expect(s.activeBytes == c.active * f.pageSize)
        #expect(s.wiredBytes == c.wired * f.pageSize)
        #expect(s.compressedBytes == c.compressed * f.pageSize)
        #expect(s.freeBytes == c.free * f.pageSize)
        #expect(s.pageSize == f.pageSize)

        let sum = s.activeBytes + s.wiredBytes + s.compressedBytes + s.inactiveBytes
            + s.purgeableBytes + s.cachedFilesBytes + s.freeBytes
        #expect(sum == s.totalBytes)
    }

    @Test("Used ratio, percent, and bar segments stay in bounds", arguments: fixtures)
    func ratiosInBounds(_ f: Fixture) {
        let s = Self.snapshot(f)
        #expect(s.appUsedBytes <= s.totalBytes)
        #expect(s.usedRatio >= 0 && s.usedRatio <= 1)
        #expect(s.memoryUsedPercent == 65) // 40 + 15 + 10
        let fractions = s.barSegmentFractions
        #expect(fractions.count == 4)
        #expect(fractions.allSatisfy { $0 >= 0 && $0.isFinite })
        #expect(fractions.reduce(0, +) <= 1.0 + 1e-9)
        #expect(s.swapUsedRatio == 0.25)
        #expect(s.swapUsedPercent == 25)

        // UI segmented-bar geometry across Overlay (336pt), MenuBar (356pt), and Dashboard (960pt) widths.
        for containerWidth in [304.0, 324.0, 820.0, 960.0] {
            let trackWidth = max(0, containerWidth - 1.5 * 4)
            let segmentWidths = fractions.map { trackWidth * $0 }
            #expect(segmentWidths.allSatisfy { $0 >= 0 && $0.isFinite })
            #expect(segmentWidths.reduce(0, +) <= trackWidth + 1e-6)
        }
    }

    @Test("Memory capacity renders as whole GB label", arguments: capacitiesGB)
    func capacityLabel(_ gb: UInt64) {
        let label = ByteFormatting.memoryString(gb * Self.gib)
        #expect(label.contains("\(gb)"), "label was \(label)")
        #expect(label.contains("GB"), "label was \(label)")
    }

    @Test("Kernel counters over-reporting total RAM are clamped")
    func overReportClamped() {
        let f = Fixture(capacityGB: 8, pageSize: 16_384)
        let totalPages = 8 * Self.gib / f.pageSize
        // Transient state: active+wired+compressed > physical memory.
        let s = Self.snapshot(f, counts: VMPageCounts(active: totalPages, wired: totalPages / 2, compressed: totalPages / 2))
        #expect(s.usedRatio == 1.0)
        #expect(s.memoryUsedPercent == 100)
        #expect(s.barSegmentFractions.reduce(0, +) <= 1.0 + 1e-9)
    }

    @Test("Maximum natural_t page counts at 16 KB pages do not overflow UInt64")
    func maxNaturalCounts() {
        let maxPages = UInt64(UInt32.max)
        let s = MemorySnapshot.fromPageCounts(
            VMPageCounts(active: maxPages, wired: maxPages, compressed: maxPages, inactive: maxPages, purgeable: maxPages, external: maxPages, free: maxPages),
            pageSize: 16_384,
            totalBytes: 512 * Self.gib,
            chipName: "Fixture",
            swapTotalBytes: 0,
            swapUsedBytes: 0,
            pressureLevel: .critical
        )
        #expect(s.activeBytes == maxPages * 16_384)
        #expect(s.usedRatio == 1.0)
    }

    @Test("Saturating arithmetic never traps at UInt64 limits")
    func saturatingMath() {
        #expect(ByteMath.saturatingMultiply(.max, 2) == .max)
        #expect(ByteMath.saturatingAdd(.max, 1) == .max)
        #expect(ByteMath.saturatingMultiply(1 << 20, 16_384) == (1 << 20) * 16_384)
        #expect(ByteMath.signedDelta(after: 10, before: 4) == 6)
        #expect(ByteMath.signedDelta(after: 4, before: 10) == -6)
        #expect(ByteMath.signedDelta(after: .max, before: 0) == .max)
        #expect(ByteMath.signedDelta(after: 0, before: .max) == .min)
        // Formatter input is clamped, must not crash.
        #expect(!ByteFormatting.string(.max).isEmpty)
        #expect(!ByteFormatting.memoryString(.max).isEmpty)
    }

    @Test("Zero total RAM (sysctl failure) yields safe zero ratios")
    func zeroTotal() {
        let s = MemorySnapshot.fromPageCounts(
            VMPageCounts(active: 10),
            pageSize: 16_384,
            totalBytes: 0,
            chipName: "Fixture",
            swapTotalBytes: 0,
            swapUsedBytes: 0,
            pressureLevel: .unknown
        )
        #expect(s.usedRatio == 0)
        #expect(s.memoryUsedPercent == 0)
        #expect(s.barSegmentFractions == [0, 0, 0, 0])
    }

    @Test("PurgeResult delta is signed and overflow-safe")
    func purgeDelta() {
        let gained = PurgeResult(succeeded: true, method: "t", beforeReclaimableBytes: 0, afterReclaimableBytes: 0, beforeFreeBytes: 2 * Self.gib, afterFreeBytes: 3 * Self.gib, message: "")
        #expect(gained.deltaFreeBytes == Int64(Self.gib))
        let lost = PurgeResult(succeeded: true, method: "t", beforeReclaimableBytes: 0, afterReclaimableBytes: 0, beforeFreeBytes: 3 * Self.gib, afterFreeBytes: 2 * Self.gib, message: "")
        #expect(lost.deltaFreeBytes == -Int64(Self.gib))
    }

    @Test("Scan report totals saturate instead of trapping")
    func scanTotalsSaturate() {
        let items = (0..<3).map { i in
            JunkItem(id: "\(i)", name: "x", path: URL(fileURLWithPath: "/tmp/x\(i)"), category: .appCaches, safetyTier: .safe, sizeBytes: .max / 2, fileCount: 1, reason: "fixture")
        }
        let report = ScanReport(durationMs: 0, items: items)
        #expect(report.totalReclaimableBytes == .max)
    }

    // MARK: - Runtime checks on the current host (whatever Apple Silicon Mac runs the tests)

    @Test("Page size is detected dynamically and matches the kernel")
    func dynamicPageSize() {
        let monitor = MemoryMonitor()
        let snap = monitor.currentSnapshot()
        #expect(snap.pageSize == UInt64(sysconf(_SC_PAGESIZE)) || snap.pageSize == UInt64(getpagesize()))
        #expect(snap.pageSize.nonzeroBitCount == 1, "page size must be a power of two")
    }

    @Test("Total RAM is read from the host, not hardcoded")
    func dynamicTotalRAM() {
        var memsize: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        #expect(sysctlbyname("hw.memsize", &memsize, &size, nil, 0) == 0)
        #expect(MemoryMonitor().currentSnapshot().totalBytes == memsize)
    }

    @Test("Repeated sampling does not leak Mach host port references")
    func noHostPortLeak() {
        func hostPortRefs() -> mach_port_urefs_t {
            let host = mach_host_self()
            var refs: mach_port_urefs_t = 0
            mach_port_get_refs(mach_task_self_, host, MACH_PORT_RIGHT_SEND, &refs)
            mach_port_deallocate(mach_task_self_, host)
            return refs
        }
        let monitor = MemoryMonitor()
        let before = hostPortRefs()
        for _ in 0..<500 { _ = monitor.currentSnapshot() }
        let after = hostPortRefs()
        #expect(after <= before + 1, "host port urefs grew from \(before) to \(after)")
    }
}
