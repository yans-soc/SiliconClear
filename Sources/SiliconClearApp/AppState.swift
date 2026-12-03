import AppKit
import Foundation
import Observation
import os
import SiliconClearCore

@MainActor
@Observable
public final class AppState {
    public var memorySnapshot: MemorySnapshot
    public var topProcesses: [ProcessMemoryInfo] = []
    public var diskSnapshot: DiskSnapshot
    public var scanReport: ScanReport?
    public var largeFiles: [LargeFileEntry] = []
    public var isScanningLargeFiles = false
    public var preferences: AppPreferences
    public var activityHistory: [ActivityEntry]
    public var launchAgentStatus: LaunchAgentStatus
    public var installStatus: InstallStatus
    public var appLogoImage: NSImage?

    public var isScanning = false
    public var isCleaning = false
    public var isPurging = false
    public var statusBanner: String?
    public var lastCleanResult: CleanResult?
    public var lastPurgeResult: PurgeResult?
    public var dryRunPreviewResult: CleanResult?
    public var dryRunPreviewItems: [JunkItem] = []
    public var showDryRunSheet = false

    public weak var dashboardWindow: NSWindow?
    public var selectedTabName: String = "Auto Scan & Cleaner"
    public var searchText: String = ""
    public var memoryHistory: [Int] = []
    public var isDashboardVisible = true
    public var isDashboardMinimized = false
    public var isOverlayManuallyHidden = false
    public var isOverlayManuallyShown = false
    public var isOverlayVisible = false
    public var openDashboardAction: (() -> Void)?

    private let memoryMonitor = MemoryMonitor()
    private let scanner = JunkScanner()
    private let storageAnalyzer = StorageAnalyzer()
    private let cleaner = JunkCleaner()
    private let engine = AutoClearEngine()
    private let settingsStore = SettingsStore()
    private let launchAgentManager = LaunchAgentManager()
    private let installManager = InstallManager()
    private let notifications = NotificationService()
    private let pressureObserver = MemoryPressureObserver()
    private let overlayController = OverlayWindowController()

    private var hasStarted = false
    private var telemetryTimer: Timer?
    private var autoCleanTimer: Timer?
    private var lastAutoCleanAt: Date?
    private var lastAutoPurgeAt: Date?
    private var lastLowDiskAlertAt: Date?
    private var isRefreshingTelemetry = false
    public private(set) var isSystemAsleep = false
    public private(set) var sleepTransitionCount = 0
    public private(set) var wakeTransitionCount = 0
    public private(set) var telemetrySampleCount: UInt64 = 0
    @ObservationIgnored nonisolated(unsafe) private var powerObservers: [NSObjectProtocol] = []
    @ObservationIgnored private let lifecycleLogger = Logger(subsystem: "com.siliconclear.app", category: "Lifecycle")

    public var isTelemetryPollingActive: Bool {
        telemetryTimer?.isValid == true && !isSystemAsleep
    }

    public init() {
        let monitor = MemoryMonitor()
        self.memorySnapshot = monitor.currentSnapshot()
        self.diskSnapshot = DiskStats.currentBootVolumeSnapshot()
        self.preferences = settingsStore.loadPreferences()
        self.activityHistory = settingsStore.loadHistory()
        self.launchAgentStatus = launchAgentManager.status()
        self.installStatus = installManager.currentStatus()
        self.appLogoImage = Self.loadBundledLogo()
        self.memoryHistory = [self.memorySnapshot.memoryUsedPercent]
    }

    private static func loadBundledLogo() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }

    public func start() {
        guard !hasStarted else { return }
        hasStarted = true
        applyAppearance()
        notifications.requestPermissionIfBundled()
        refreshTelemetry()

        startTelemetryTimer()
        observeSleepWake()

        pressureObserver.start { [weak self] level in
            Task { @MainActor in
                self?.handleMemoryPressureEvent(level)
            }
        }

        restartAutomationTimer()
        updateOverlayVisibility()

        if preferences.autoScanOnLaunch && scanReport == nil {
            Task {
                await runScan()
            }
        }
    }

    private func startTelemetryTimer() {
        telemetryTimer?.invalidate()
        let timer = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshTelemetry()
            }
        }
        timer.tolerance = 0.5
        // .common keeps the menu bar % updating while menus / scroll views are tracking.
        RunLoop.main.add(timer, forMode: .common)
        telemetryTimer = timer
    }

    /// Pauses polling across system sleep and refreshes immediately on wake so the UI never
    /// shows pre-sleep numbers and no ticks pile up while the Mac is asleep.
    private func observeSleepWake() {
        guard powerObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        powerObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSystemAsleep = true
                self.sleepTransitionCount += 1
                self.telemetryTimer?.invalidate()
                self.telemetryTimer = nil
                self.autoCleanTimer?.invalidate()
                self.autoCleanTimer = nil
                self.lifecycleLogger.notice("System willSleep (#\(self.sleepTransitionCount, privacy: .public)): telemetry and automation timers paused.")
            }
        })
        powerObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSystemAsleep = false
                self.wakeTransitionCount += 1
                self.refreshTelemetry()
                self.startTelemetryTimer()
                self.restartAutomationTimer()
                self.updateOverlayVisibility()
                self.lifecycleLogger.notice("System didWake (#\(self.wakeTransitionCount, privacy: .public)): timers resumed, telemetry refreshed, overlay synced.")
            }
        })
    }

    public func refreshTelemetry() {
        // Skip if the previous sample is still in flight so slow samples never stack up.
        guard !isRefreshingTelemetry, !isSystemAsleep else { return }
        isRefreshingTelemetry = true
        let monitor = memoryMonitor
        Task.detached(priority: .utility) {
            let mem = monitor.currentSnapshot()
            let procs = monitor.topProcesses(limit: 12)
            let disk = DiskStats.currentBootVolumeSnapshot()
            await MainActor.run {
                guard !self.isSystemAsleep else {
                    self.isRefreshingTelemetry = false
                    return
                }
                self.memorySnapshot = mem
                self.topProcesses = procs
                self.diskSnapshot = disk
                self.memoryHistory.append(mem.memoryUsedPercent)
                if self.memoryHistory.count > 8 {
                    self.memoryHistory.removeFirst(self.memoryHistory.count - 8)
                }
                self.telemetrySampleCount &+= 1
                self.isRefreshingTelemetry = false
                self.evaluateSmartAlerts(disk: disk)
            }
        }
    }

    private func evaluateSmartAlerts(disk: DiskSnapshot) {
        guard preferences.enableNotifications else { return }
        let lowDiskThresholdBytes: UInt64 = 15 * 1_073_741_824 // 15 GB
        if disk.importantAvailableBytes > 0 && disk.importantAvailableBytes < lowDiskThresholdBytes {
            let now = Date()
            if lastLowDiskAlertAt == nil || now.timeIntervalSince(lastLowDiskAlertAt!) >= 1800 {
                lastLowDiskAlertAt = now
                notifications.notify(
                    title: "SiliconClear: Ruang Disk Menipis",
                    body: "Sisa ruang disk \(ByteFormatting.string(disk.importantAvailableBytes)). Buka Auto Scan & Cleaner untuk meninjau cache aman."
                )
            }
        }
    }

    public func runScan() async {
        guard !isScanning else { return }
        isScanning = true
        statusBanner = "Sedang memindai cache..."
        let localScanner = scanner
        let currentPrefs = preferences

        let report = await Task.detached(priority: .userInitiated) {
            localScanner.scanAll(preferences: currentPrefs)
        }.value

        self.scanReport = report
        self.isScanning = false
        if report.items.isEmpty {
            self.statusBanner = "Tidak ditemukan file yang dapat dibersihkan."
        } else {
            self.statusBanner = "Scan selesai. \(ByteFormatting.string(report.safeReclaimableBytes)) dapat dibersihkan dengan aman."
        }
    }

    public func toggleSelection(itemID: String) {
        guard var report = scanReport,
              let idx = report.items.firstIndex(where: { $0.id == itemID }) else { return }
        var updated = report.items
        updated[idx].isSelected.toggle()
        report = ScanReport(scannedAt: report.scannedAt, durationMs: report.durationMs, items: updated)
        scanReport = report
        let selectedCount = updated.filter(\.isSelected).count
        if selectedCount > 0 {
            statusBanner = "\(ByteFormatting.string(report.selectedBytes)) (\(selectedCount) item) dipilih untuk dibersihkan."
        } else {
            statusBanner = "Tidak ada item yang dipilih."
        }
    }

    public func selectAllSafeOnly() {
        guard let report = scanReport else { return }
        let updated = report.items.map { item -> JunkItem in
            var copy = item
            copy.isSelected = item.isAutoClearEligible
            return copy
        }
        let nextReport = ScanReport(scannedAt: report.scannedAt, durationMs: report.durationMs, items: updated)
        scanReport = nextReport
        statusBanner = "\(ByteFormatting.string(nextReport.selectedBytes)) dipilih untuk dibersihkan."
    }

    public func cleanSelected(dryRun: Bool) async {
        guard let report = scanReport, !isCleaning else { return }
        let targets = report.items.filter(\.isSelected)
        if dryRun {
            runDryRunPreview(items: targets)
        } else {
            await executeClean(items: targets, label: "Clean Selected")
        }
    }

    public func cleanAllSafe(dryRun: Bool = false) async {
        if scanReport == nil {
            await runScan()
        }
        guard let report = scanReport, !isCleaning else { return }
        let targets = report.items.filter(\.isAutoClearEligible)
        if dryRun {
            runDryRunPreview(items: targets)
        } else {
            await executeClean(items: targets, label: "Auto-Clear Safe")
        }
    }

    private func runDryRunPreview(items: [JunkItem]) {
        guard !items.isEmpty else {
            statusBanner = "Tidak ada item yang dipilih untuk simulasi Dry Run."
            return
        }
        let result = cleaner.clean(
            items: items,
            dryRun: true,
            moveToTrashWhenSupported: preferences.moveToTrashInsteadOfDelete
        )
        dryRunPreviewItems = items
        dryRunPreviewResult = result
        showDryRunSheet = true
        statusBanner = "Simulasi Dry Run: \(ByteFormatting.string(result.freedBytes)) dari \(result.removedItemCount) item siap dibersihkan."
    }

    private func executeClean(items: [JunkItem], label: String) async {
        guard !items.isEmpty else {
            statusBanner = "Tidak ada item yang dipilih untuk dibersihkan."
            return
        }

        isCleaning = true
        statusBanner = "Sedang membersihkan file..."
        let localCleaner = cleaner
        let moveToTrash = preferences.moveToTrashInsteadOfDelete

        let result = await Task.detached(priority: .userInitiated) {
            localCleaner.clean(items: items, dryRun: false, moveToTrashWhenSupported: moveToTrash)
        }.value

        self.lastCleanResult = result
        self.isCleaning = false

        let entry = ActivityEntry(
            kind: label,
            summary: "Membersihkan \(result.removedItemCount) item (\(result.removedFileCount) file)",
            bytesFreed: result.freedBytes
        )
        settingsStore.appendHistory(entry)
        activityHistory = settingsStore.loadHistory()
        if !result.failures.isEmpty {
            statusBanner = "Sebagian file tidak dapat dibersihkan (\(ByteFormatting.string(result.freedBytes)) file dihapus). Lihat detail."
        } else if let delta = result.diskDeltaBytes, delta > 0 {
            statusBanner = "Berhasil menghapus \(ByteFormatting.string(result.freedBytes)) file (ruang APFS bertambah \(ByteFormatting.string(UInt64(delta))))."
        } else {
            statusBanner = "Berhasil menghapus \(ByteFormatting.string(result.freedBytes)) file."
        }
        if preferences.enableNotifications && result.freedBytes > 0 {
            notifications.notify(
                title: "SiliconClear",
                body: "Berhasil membersihkan \(ByteFormatting.string(result.freedBytes))."
            )
        }
        await runScan()
        refreshTelemetry()
    }

    public func purgeRAM(allowAdminPrompt: Bool = true) async {
        guard !isPurging else { return }
        isPurging = true
        statusBanner = "Menjalankan purge memori & disk cache..."
        let monitor = memoryMonitor

        let result = await Task.detached(priority: .userInitiated) {
            monitor.purgeMemory(allowAdminPrompt: allowAdminPrompt)
        }.value

        self.lastPurgeResult = result
        self.isPurging = false
        refreshTelemetry()

        if result.succeeded {
            let reclaimed = UInt64(max(0, result.deltaFreeBytes))
            let entry = ActivityEntry(
                kind: "RAM Purge",
                summary: result.method,
                bytesFreed: reclaimed
            )
            settingsStore.appendHistory(entry)
            activityHistory = settingsStore.loadHistory()
            statusBanner = "\(result.message) Free delta: \(ByteFormatting.memoryString(reclaimed))."
        } else {
            statusBanner = result.message
        }
    }

    public func terminateProcess(_ proc: ProcessMemoryInfo, force: Bool = false) {
        if memoryMonitor.terminateApp(pid: proc.pid, force: force) {
            statusBanner = "Mengirim sinyal keluar ke \(proc.name)."
            Task {
                try? await Task.sleep(for: .seconds(1))
                refreshTelemetry()
            }
        } else {
            statusBanner = "Tidak dapat menutup \(proc.name) (hanya app user yang bisa ditutup langsung)."
        }
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func savePreferences(_ updated: AppPreferences) {
        let notificationsJustEnabled = !self.preferences.enableNotifications && updated.enableNotifications
        self.preferences = updated
        settingsStore.savePreferences(updated)
        if notificationsJustEnabled {
            notifications.requestPermissionIfBundled()
        }
        applyAppearance()
        restartAutomationTimer()
        updateOverlayVisibility()
    }

    public func setAppearanceMode(_ mode: AppAppearanceMode) {
        guard preferences.appearanceMode != mode else { return }
        var copy = preferences
        copy.appearanceMode = mode
        savePreferences(copy)
        statusBanner = "Tampilan diubah ke \(mode.label)."
    }

    public func toggleAppearanceMode() {
        setAppearanceMode(preferences.appearanceMode == .dark ? .light : .dark)
    }

    public func applyAppearance() {
        let mode = preferences.appearanceMode
        let nsAppearance = NSAppearance(named: mode == .light ? .aqua : .darkAqua)
        NSApp?.appearance = nsAppearance
        let colors = SCSemanticColors.forMode(mode, theme: preferences.selectedTheme)
        if let window = dashboardWindow {
            window.appearance = nsAppearance
            window.backgroundColor = colors.shellNSColor
        }
        overlayController.applyAppearance(mode: mode)
    }

    public func updateOverlayVisibility() {
        let shouldShow: Bool
        if isOverlayManuallyHidden {
            shouldShow = false
        } else if isOverlayManuallyShown {
            shouldShow = true
        } else {
            switch preferences.overlayDisplayMode {
            case .always:
                shouldShow = true
            case .whenMinimized:
                shouldShow = (isDashboardMinimized || !isDashboardVisible)
            case .off:
                shouldShow = false
            }
        }

        isOverlayVisible = shouldShow
        overlayController.syncVisibility(
            shouldShow: shouldShow,
            corner: preferences.overlayCorner,
            customOrigin: customOverlayPoint,
            isPinned: preferences.isOverlayPinned,
            state: self,
            onRestoreDashboard: { [weak self] in
                self?.restoreDashboard()
            }
        )
    }

    private var customOverlayPoint: NSPoint? {
        guard let x = preferences.overlayCustomX, let y = preferences.overlayCustomY else { return nil }
        return NSPoint(x: x, y: y)
    }

    public func saveOverlayCustomPosition(_ origin: NSPoint) {
        var copy = preferences
        copy.overlayCustomX = origin.x
        copy.overlayCustomY = origin.y
        preferences = copy
        settingsStore.savePreferences(copy)
    }

    public func setOverlayDisplayMode(_ mode: OverlayDisplayMode) {
        var copy = preferences
        copy.overlayDisplayMode = mode
        switch mode {
        case .always:
            isOverlayManuallyHidden = false
            isOverlayManuallyShown = false
            statusBanner = "Mode Overlay: Selalu tampil di layar."
        case .whenMinimized:
            isOverlayManuallyHidden = false
            isOverlayManuallyShown = false
            statusBanner = "Mode Overlay: Tampil otomatis saat Dashboard diminimize / ditutup."
        case .off:
            isOverlayManuallyShown = false
            isOverlayManuallyHidden = true
            statusBanner = "Mode Overlay dinonaktifkan."
        }
        savePreferences(copy)
    }

    public func setOverlayCorner(_ corner: OverlayCorner) {
        var copy = preferences
        copy.overlayCorner = corner
        copy.overlayCustomX = nil
        copy.overlayCustomY = nil
        copy.isOverlayPinned = false
        if copy.overlayDisplayMode == .off {
            copy.overlayDisplayMode = .always
        }
        isOverlayManuallyHidden = false
        isOverlayManuallyShown = true
        savePreferences(copy)
        statusBanner = "Posisi Overlay dipindahkan ke \(corner.label)."
    }

    public func toggleOverlayPin() {
        let wasVisible = isOverlayVisible
        var copy = preferences
        copy.isOverlayPinned.toggle()
        if copy.isOverlayPinned, let origin = overlayController.currentOrigin {
            copy.overlayCustomX = origin.x
            copy.overlayCustomY = origin.y
        }
        if wasVisible {
            isOverlayManuallyHidden = false
            isOverlayManuallyShown = true
        }
        savePreferences(copy)
        statusBanner = copy.isOverlayPinned
            ? "Overlay di-pin pada posisi ini (tidak menghalangi aplikasi fullscreen)."
            : "Pin overlay dilepas — overlay dapat digeser kembali."
    }

    public func showOverlayNow() {
        isOverlayManuallyHidden = false
        isOverlayManuallyShown = true
        updateOverlayVisibility()
    }

    public func hideOverlayNow() {
        isOverlayManuallyShown = false
        isOverlayManuallyHidden = true
        updateOverlayVisibility()
    }

    public func toggleOverlayVisibility() {
        if isOverlayVisible {
            hideOverlayNow()
        } else {
            showOverlayNow()
        }
    }

    public func restoreDashboard(tabName: String? = nil) {
        if let tabName {
            selectedTabName = tabName
        }
        let existingWindow = dashboardWindow
            ?? NSApp.windows.first(where: { !($0 is NSPanel) && $0.title == "SiliconClear" })
        if let window = existingWindow {
            dashboardWindow = window
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        } else {
            openDashboardAction?()
        }
        NSApp.activate()
        isDashboardVisible = true
        isDashboardMinimized = false
        updateOverlayVisibility()
    }

    public func toggleLaunchAtLogin(_ enable: Bool) {
        do {
            if enable {
                let execPath = Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments.first ?? "/Applications/SiliconClear.app/Contents/MacOS/SiliconClear"
                try launchAgentManager.install(executablePath: execPath)
                statusBanner = "LaunchAgent dipasang untuk auto-start saat login."
            } else {
                try launchAgentManager.uninstall()
                statusBanner = "LaunchAgent dihapus."
            }
        } catch {
            statusBanner = "Gagal mengubah LaunchAgent: \(error.localizedDescription)"
        }
        launchAgentStatus = launchAgentManager.status()
    }

    public func refreshInstallStatus() {
        installStatus = installManager.currentStatus()
    }

    public func installToApplications(removeExistingFirst: Bool) {
        let sourceBundle = Bundle.main.bundleURL
        do {
            try installManager.install(from: sourceBundle, removeExistingFirst: removeExistingFirst)
            refreshInstallStatus()
            statusBanner = removeExistingFirst
                ? "Instalasi lama dihapus dan SiliconClear berhasil di-reinstall ke /Applications."
                : "SiliconClear berhasil diinstall ke /Applications."
            if preferences.enableNotifications {
                notifications.notify(
                    title: "SiliconClear Installer",
                    body: statusBanner ?? "Instalasi selesai."
                )
            }
        } catch {
            statusBanner = error.localizedDescription
            if preferences.enableNotifications {
                notifications.notify(
                    title: "SiliconClear Sudah Terinstall",
                    body: error.localizedDescription
                )
            }
        }
    }

    public func uninstallFromApplications() {
        do {
            let result = try installManager.uninstall(allowAdminPrompt: true)
            launchAgentStatus = launchAgentManager.status()
            refreshInstallStatus()
            statusBanner = "Instalasi SiliconClear di \(result.removedPath) telah dihapus."
            if preferences.enableNotifications {
                notifications.notify(
                    title: "SiliconClear Uninstalled",
                    body: "Aplikasi dan LaunchAgent telah dihapus dari \(result.removedPath)."
                )
            }
            if result.shouldTerminateCurrentApp {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    NSApp.terminate(nil)
                }
            }
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    public func clearActivityHistory() {
        settingsStore.clearHistory()
        activityHistory = []
    }

    public func scanLargeFiles() async {
        guard !isScanningLargeFiles else { return }
        isScanningLargeFiles = true
        let analyzer = storageAnalyzer
        let files = await Task.detached(priority: .userInitiated) {
            analyzer.findLargeFiles(minimumBytes: 100 * 1024 * 1024, limit: 50)
        }.value
        self.largeFiles = files
        self.isScanningLargeFiles = false
        statusBanner = "Ditemukan \(files.count) file berukuran >= 100 MB (Review Only)."
    }

    public func trashLargeFile(_ file: LargeFileEntry) {
        do {
            try FileManager.default.trashItem(at: file.path, resultingItemURL: nil)
            largeFiles.removeAll { $0.id == file.id }
            settingsStore.appendHistory(
                ActivityEntry(kind: "Large File Trash", summary: file.name, bytesFreed: file.sizeBytes)
            )
            activityHistory = settingsStore.loadHistory()
            statusBanner = "Berhasil memindahkan \(file.name) ke Trash."
            refreshTelemetry()
        } catch {
            statusBanner = "Gagal memindahkan \(file.name): \(error.localizedDescription)"
        }
    }

    public func permanentlyDeleteLargeFile(_ file: LargeFileEntry) {
        let decision = SafetyGuard().validateLargeFileDeletion(file.path)
        guard decision.allowed else {
            statusBanner = "Diblokir SafetyGuard: \(decision.reason)"
            return
        }

        do {
            try FileManager.default.removeItem(at: file.path)
            largeFiles.removeAll { $0.id == file.id }
            settingsStore.appendHistory(
                ActivityEntry(kind: "Large File Delete", summary: "\(file.name) (Permanen)", bytesFreed: file.sizeBytes)
            )
            activityHistory = settingsStore.loadHistory()
            statusBanner = "Berhasil menghapus permanen \(file.name) (\(ByteFormatting.string(file.sizeBytes)))."
            refreshTelemetry()
        } catch {
            statusBanner = "Gagal menghapus permanen \(file.name): \(error.localizedDescription)"
        }
    }

    private func restartAutomationTimer() {
        autoCleanTimer?.invalidate()
        let timer = Timer(timeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.evaluateAutomationCycle()
            }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        autoCleanTimer = timer
    }

    private func evaluateAutomationCycle() async {
        guard preferences.autoCleanSafeJunk, !isScanning, !isCleaning else { return }
        let localScanner = scanner
        let currentPrefs = preferences
        let report = await Task.detached(priority: .utility) {
            localScanner.scanAll(preferences: currentPrefs)
        }.value
        self.scanReport = report

        let decision = engine.evaluateScheduledAutoClean(
            report: report,
            preferences: preferences,
            lastAutoCleanAt: lastAutoCleanAt
        )
        guard decision.shouldCleanSafeJunk else { return }

        lastAutoCleanAt = Date()
        let result = await Task.detached(priority: .utility) { [engine, preferences] in
            engine.runSafeAutoClean(report: report, preferences: preferences)
        }.value

        if result.freedBytes > 0 {
            let entry = ActivityEntry(
                kind: "Auto-Clean",
                summary: decision.reason,
                bytesFreed: result.freedBytes
            )
            settingsStore.appendHistory(entry)
            activityHistory = settingsStore.loadHistory()
            await runScan()
        }
    }

    private func handleMemoryPressureEvent(_ level: MemoryPressureLevel) {
        refreshTelemetry()
        guard engine.shouldTriggerAutoPurge(
            pressure: level,
            preferences: preferences,
            lastAutoPurgeAt: lastAutoPurgeAt
        ) else { return }

        lastAutoPurgeAt = Date()
        Task {
            // In background critical pressure, only use non-interactive sudo -n purge so no blocking modal pops up unexpectedly
            let monitor = memoryMonitor
            let result = await Task.detached(priority: .utility) {
                monitor.purgeMemory(allowAdminPrompt: false)
            }.value
            if result.succeeded {
                let reclaimed = UInt64(max(0, result.deltaFreeBytes))
                settingsStore.appendHistory(
                    ActivityEntry(kind: "Auto-Purge", summary: "Critical pressure relief", bytesFreed: reclaimed)
                )
                activityHistory = settingsStore.loadHistory()
                if preferences.enableNotifications {
                    notifications.notify(
                        title: "SiliconClear Memory Guard",
                        body: "Memory pressure Critical terdeteksi — cache RAM dibersihkan."
                    )
                }
            } else if preferences.enableNotifications {
                notifications.notify(
                    title: "Memory Pressure Critical",
                    body: "Tekanan memori macOS Critical. Tinjau proses pemakai RAM terbesar di SiliconClear."
                )
            }
        }
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        powerObservers.forEach { center.removeObserver($0) }
    }
}
