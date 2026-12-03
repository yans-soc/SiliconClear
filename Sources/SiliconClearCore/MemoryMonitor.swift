import AppKit
import Darwin
import Foundation

public final class MemoryMonitor: @unchecked Sendable {
    /// `mach_host_self()` returns a new send-right reference on every call. Calling it per
    /// telemetry tick (every 3 s) leaks port urefs over long sessions, so acquire it once.
    private let host: mach_port_t

    public init() {
        host = mach_host_self()
    }

    deinit {
        mach_port_deallocate(mach_task_self_, host)
    }

    /// Page size used by `host_statistics64` counters. 16 KB on Apple Silicon today, but never assumed.
    static func resolvePageSize(host: mach_port_t) -> UInt64 {
        var pageSize: vm_size_t = 0
        if host_page_size(host, &pageSize) == KERN_SUCCESS, pageSize > 0 {
            return UInt64(pageSize)
        }
        let fallback = sysconf(_SC_PAGESIZE)
        return fallback > 0 ? UInt64(fallback) : UInt64(getpagesize())
    }

    public func currentSnapshot() -> MemorySnapshot {
        let host = self.host
        let page = Self.resolvePageSize(host: host)

        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        var vmStat = vm_statistics64_data_t()
        let result = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(host, HOST_VM_INFO64, intPtr, &count)
            }
        }

        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let chipName = readSysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let pressure = readMemoryPressureLevel()
        let swap = readSwapUsage()

        guard result == KERN_SUCCESS else {
            return MemorySnapshot(
                chipName: chipName,
                totalBytes: totalBytes,
                activeBytes: 0,
                wiredBytes: 0,
                compressedBytes: 0,
                inactiveBytes: 0,
                purgeableBytes: 0,
                cachedFilesBytes: 0,
                freeBytes: 0,
                swapTotalBytes: swap.total,
                swapUsedBytes: swap.used,
                pressureLevel: pressure,
                pageSize: page
            )
        }

        let counts = VMPageCounts(
            active: UInt64(vmStat.active_count),
            wired: UInt64(vmStat.wire_count),
            compressed: UInt64(vmStat.compressor_page_count),
            inactive: UInt64(vmStat.inactive_count),
            purgeable: UInt64(vmStat.purgeable_count),
            external: UInt64(vmStat.external_page_count),
            free: UInt64(vmStat.free_count)
        )

        return MemorySnapshot.fromPageCounts(
            counts,
            pageSize: page,
            totalBytes: totalBytes,
            chipName: chipName,
            swapTotalBytes: swap.total,
            swapUsedBytes: swap.used,
            pressureLevel: pressure
        )
    }

    public func topProcesses(limit: Int = 6) -> [ProcessMemoryInfo] {
        let pidBufferSize = proc_listallpids(nil, 0)
        guard pidBufferSize > 0 else { return [] }

        let capacity = Int(pidBufferSize) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let bytesReturned = pids.withUnsafeMutableBytes { rawBuf -> Int32 in
            proc_listallpids(rawBuf.baseAddress, Int32(rawBuf.count))
        }
        guard bytesReturned > 0 else { return [] }

        // proc_listallpids returns a PID count; clamp in case processes spawned between calls.
        let pidCount = min(Int(bytesReturned), capacity)
        let runningApps = Dictionary(
            NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var results: [ProcessMemoryInfo] = []
        results.reserveCapacity(min(pidCount, 128))

        for index in 0..<pidCount {
            let pid = pids[index]
            if pid <= 0 { continue }

            var rusage = rusage_info_v4()
            let rc = withUnsafeMutablePointer(to: &rusage) { ptr in
                UnsafeMutableRawPointer(ptr).withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { infoPtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, infoPtr)
                }
            }
            guard rc == 0, rusage.ri_phys_footprint > 0 else { continue }

            let app = runningApps[pid]
            let name = app?.localizedName ?? processName(for: pid)
            guard let name, !name.isEmpty else { continue }

            results.append(
                ProcessMemoryInfo(
                    pid: pid,
                    name: name,
                    bundleIdentifier: app?.bundleIdentifier,
                    footprintBytes: rusage.ri_phys_footprint,
                    isUserApp: app?.activationPolicy == .regular
                )
            )
        }

        return results
            .sorted { $0.footprintBytes > $1.footprintBytes }
            .prefix(limit)
            .map { $0 }
    }

    // MARK: - 1. App Allocator Memory Relief (In-Process Only)

    /// Reads the physical memory footprint (`ri_phys_footprint`) of SiliconClear's own process.
    public func currentProcessFootprintBytes() -> UInt64 {
        var rusage = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &rusage) { ptr in
            UnsafeMutableRawPointer(ptr).withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { infoPtr in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, infoPtr)
            }
        }
        return rc == 0 ? rusage.ri_phys_footprint : 0
    }

    /// Advises SiliconClear's own `libmalloc` zones to return cached unused heap pages to the kernel.
    ///
    /// Important: This function ONLY affects SiliconClear's own process allocator cache.
    /// It does NOT clean system-wide RAM, does NOT touch other processes' memory, and may
    /// legitimately return `0` bytes when no freed magazine pages are being retained.
    public func relieveOwnAllocatorCache() -> AllocatorReliefReport {
        let beforeFootprint = currentProcessFootprintBytes()
        let cpuStartNs = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let relieved = malloc_zone_pressure_relief(nil, 0)
        let cpuEndNs = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let afterFootprint = currentProcessFootprintBytes()

        let cpuUs = cpuEndNs >= cpuStartNs ? (cpuEndNs - cpuStartNs) / 1_000 : 0
        return AllocatorReliefReport(
            allocatorReturnedBytes: UInt64(max(0, relieved)),
            processFootprintBeforeBytes: beforeFootprint,
            processFootprintAfterBytes: afterFootprint,
            cpuDurationMicroseconds: cpuUs
        )
    }

    // MARK: - System Disk & VFS Cache Purge (/usr/sbin/purge)

    /// Relieves SiliconClear's own allocator cache first, then attempts `/usr/sbin/purge`
    /// (via passwordless `sudo -n` or Administrator prompt) to flush macOS disk/VFS buffers.
    /// Never claims to reclaim active or anonymous memory belonging to other applications.
    public func purgeMemory(allowAdminPrompt: Bool) -> PurgeResult {
        let before = currentSnapshot()
        let relief = relieveOwnAllocatorCache()

        // Try passwordless sudo first in case user configured NOPASSWD for /usr/sbin/purge.
        if runProcess("/usr/bin/sudo", arguments: ["-n", "/usr/sbin/purge"]).exitCode == 0 {
            let after = currentSnapshot()
            return PurgeResult(
                succeeded: true,
                method: "System Disk Buffer Purge (sudo -n)",
                beforeReclaimableBytes: before.reclaimableEstimateBytes,
                afterReclaimableBytes: after.reclaimableEstimateBytes,
                beforeFreeBytes: before.freeBytes,
                afterFreeBytes: after.freeBytes,
                allocatorRelief: relief,
                message: "Buffer disk & cache file tidak aktif dibersihkan via /usr/sbin/purge (tidak menyentuh RAM milik aplikasi lain)."
            )
        }

        if allowAdminPrompt {
            let script = "do shell script \"/usr/sbin/purge\" with administrator privileges"
            let res = runProcess("/usr/bin/osascript", arguments: ["-e", script])
            let after = currentSnapshot()
            if res.exitCode == 0 {
                return PurgeResult(
                    succeeded: true,
                    method: "System Disk Buffer Purge (Admin)",
                    beforeReclaimableBytes: before.reclaimableEstimateBytes,
                    afterReclaimableBytes: after.reclaimableEstimateBytes,
                    beforeFreeBytes: before.freeBytes,
                    afterFreeBytes: after.freeBytes,
                    allocatorRelief: relief,
                    message: "Buffer disk & cache file tidak aktif dibersihkan via /usr/sbin/purge (tidak menyentuh RAM milik aplikasi lain)."
                )
            } else {
                return PurgeResult(
                    succeeded: false,
                    method: "Admin Prompt Cancelled/Failed",
                    beforeReclaimableBytes: before.reclaimableEstimateBytes,
                    afterReclaimableBytes: after.reclaimableEstimateBytes,
                    beforeFreeBytes: before.freeBytes,
                    afterFreeBytes: after.freeBytes,
                    allocatorRelief: relief,
                    message: res.stderr.isEmpty
                        ? "Purge sistem dibatalkan pengguna (hanya cache allocator internal SiliconClear \(ByteFormatting.exactMemoryString(relief.allocatorReturnedBytes)) yang dilepas)."
                        : res.stderr
                )
            }
        }

        let after = currentSnapshot()
        return PurgeResult(
            succeeded: false,
            method: "In-Process Allocator Relief Only",
            beforeReclaimableBytes: before.reclaimableEstimateBytes,
            afterReclaimableBytes: after.reclaimableEstimateBytes,
            beforeFreeBytes: before.freeBytes,
            afterFreeBytes: after.freeBytes,
            allocatorRelief: relief,
            message: "Hanya cache allocator internal SiliconClear (\(ByteFormatting.exactMemoryString(relief.allocatorReturnedBytes))) yang dilepas. /usr/sbin/purge memerlukan izin Administrator; SiliconClear tidak membebaskan RAM milik aplikasi lain."
        )
    }

    public func terminateApp(pid: Int32, force: Bool = false) -> Bool {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.processIdentifier == pid }) else {
            return false
        }
        if app.bundleIdentifier == Bundle.main.bundleIdentifier {
            return false
        }
        return force ? app.forceTerminate() : app.terminate()
    }

    private func processName(for pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 2)
        let len = proc_name(pid, &buffer, UInt32(buffer.count))
        if len > 0 {
            let bytes = buffer.prefix(Int(len)).map { UInt8(bitPattern: $0) }
            return String(decoding: bytes, as: UTF8.self)
        }
        var pathBuf = [CChar](repeating: 0, count: 4096)
        let pathLen = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
        if pathLen > 0 {
            let bytes = pathBuf.prefix(Int(pathLen)).map { UInt8(bitPattern: $0) }
            let path = String(decoding: bytes, as: UTF8.self)
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return nil
    }

    private func readMemoryPressureLevel() -> MemoryPressureLevel {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return .unknown
        }
        switch level {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return .unknown
        }
    }

    private func readSwapUsage() -> (total: UInt64, used: UInt64) {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else {
            return (0, 0)
        }
        return (swap.xsu_total, swap.xsu_used)
    }

    private func readSysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else {
            return nil
        }
        let trimmed = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: trimmed, as: UTF8.self)
    }

    private func runProcess(_ launchPath: String, arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        return (
            process.terminationStatus,
            String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        )
    }
}

// MARK: - 2. System Memory Pressure Monitoring (Read-Only Kernel Events)

/// Observes system-wide kernel memory pressure transitions via `DispatchSourceMemoryPressure`.
/// Purely observational; does not modify or reclaim memory of any process.
public final class MemoryPressureObserver {
    private var source: DispatchSourceMemoryPressure?

    public init() {}

    public func start(handler: @escaping @Sendable (MemoryPressureLevel) -> Void) {
        stop()
        let src = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .global(qos: .utility))
        src.setEventHandler { [weak src] in
            guard let src else { return }
            let event = src.data
            if event.contains(.critical) {
                handler(.critical)
            } else if event.contains(.warning) {
                handler(.warning)
            } else if event.contains(.normal) {
                handler(.normal)
            }
        }
        src.resume()
        self.source = src
    }

    public func stop() {
        source?.cancel()
        source = nil
    }

    deinit {
        stop()
    }
}
