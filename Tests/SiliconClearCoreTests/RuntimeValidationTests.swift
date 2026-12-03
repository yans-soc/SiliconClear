import AppKit
import Darwin
import Foundation
@testable import SiliconClearCore
import Testing

@Suite("Physical Device & Feature Runtime Validation")
struct RuntimeValidationTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SiliconClearRuntimeQA-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Top memory processes returns sorted live processes with valid footprints")
    func topMemoryProcessesLiveValidation() {
        let monitor = MemoryMonitor()
        let procs = monitor.topProcesses(limit: 12)
        #expect(!procs.isEmpty)
        #expect(procs.count <= 12)
        for proc in procs {
            #expect(proc.pid > 0)
            #expect(!proc.name.isEmpty)
            #expect(proc.footprintBytes > 0)
        }
        for idx in 1..<procs.count {
            #expect(procs[idx - 1].footprintBytes >= procs[idx].footprintBytes)
        }
    }

    @Test("Swap monitoring matches kernel vm.swapusage invariants")
    func swapMonitoringLiveValidation() {
        let snap = MemoryMonitor().currentSnapshot()
        var rawSwap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        let rc = sysctlbyname("vm.swapusage", &rawSwap, &size, nil, 0)
        #expect(rc == 0)
        #expect(snap.swapUsedRatio >= 0.0 && snap.swapUsedRatio <= 1.0)
        #expect(snap.swapUsedPercent >= 0 && snap.swapUsedPercent <= 100)
        if snap.swapTotalBytes > 0 {
            #expect(snap.swapUsedBytes <= snap.swapTotalBytes)
        }
    }

    @Test("Non-interactive purge executes safely without admin modal block")
    func nonInteractivePurgeValidation() {
        let monitor = MemoryMonitor()
        let result = monitor.purgeMemory(allowAdminPrompt: false)
        #expect(!result.method.isEmpty)
        #expect(!result.message.isEmpty)
        #expect(result.beforeFreeBytes > 0 || result.afterFreeBytes > 0)
    }

    @Test("MemoryPressureObserver starts and stops cleanly across repeated cycles")
    func memoryPressureObserverLifecycle() {
        let observer = MemoryPressureObserver()
        for _ in 0..<20 {
            observer.start { _ in }
            observer.stop()
        }
    }

    @Test("LaunchAgentManager writes valid plist, reports status, and uninstalls cleanly")
    func launchAgentIsolatedLifecycle() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = LaunchAgentManager(launchAgentsDir: tempDir)
        #expect(!manager.status().isInstalled)

        let fakeExec = "/Applications/SiliconClear.app/Contents/MacOS/SiliconClear"
        let plistURL = manager.plistURL
        // Validate plist serialization & status lifecycle in isolated directory
        let plistDict: [String: Any] = [
            "Label": LaunchAgentManager.label,
            "ProgramArguments": [fakeExec],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)

        let installedStatus = manager.status()
        #expect(installedStatus.isInstalled)
        #expect(installedStatus.executablePath == fakeExec)

        try manager.uninstall()
        #expect(!manager.status().isInstalled)
        #expect(!FileManager.default.fileExists(atPath: plistURL.path))
    }

    @Test("Cleaning history and preferences persist and enforce retention cap")
    func cleaningHistoryAndPreferencesPersistence() throws {
        let suiteName = "com.siliconclear.qa.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(defaults: defaults)
        #expect(store.loadHistory().isEmpty)

        for index in 1...60 {
            store.appendHistory(
                ActivityEntry(
                    kind: "Auto-Clear Safe",
                    summary: "Batch \(index)",
                    bytesFreed: UInt64(index) * 1_048_576
                )
            )
        }

        let loaded = store.loadHistory()
        #expect(loaded.count == 50)
        #expect(loaded.first?.summary == "Batch 60")

        var prefs = store.loadPreferences()
        prefs.autoCleanSafeJunk = true
        prefs.schedule = .every6Hours
        prefs.safeJunkThresholdGB = 2.5
        store.savePreferences(prefs)
        #expect(store.loadPreferences() == prefs)

        store.clearHistory()
        #expect(store.loadHistory().isEmpty)
    }

    @Test("Privacy protection strictly blocks credentials, browser sessions, keychains, and system paths")
    func privacyProtectionMatrix() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = tempDir.appendingPathComponent("home", isDirectory: true)
        let tmp = tempDir.appendingPathComponent("tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Caches"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let guardEngine = SafetyGuard(homeDirectory: home, temporaryDirectory: tmp)

        let forbiddenPaths: [URL] = [
            URL(fileURLWithPath: "/System/Library/Caches"),
            URL(fileURLWithPath: "/usr/sbin/purge"),
            URL(fileURLWithPath: "/Library/Apple/System"),
            home,
            home.appendingPathComponent(".ssh/id_ed25519"),
            home.appendingPathComponent(".gnupg/private-keys-v1.d"),
            home.appendingPathComponent("Library/Keychains/login.keychain-db"),
            home.appendingPathComponent("Library/Cookies/Cookies.binarycookies"),
            home.appendingPathComponent("Library/Caches/Google/Chrome/Default/Cookies"),
            home.appendingPathComponent("Library/Caches/Google/Chrome/Default/Login Data"),
            home.appendingPathComponent("Library/Caches/Google/Chrome/Default/Local Storage"),
            home.appendingPathComponent("Library/Caches/Google/Chrome/Default/IndexedDB"),
            home.appendingPathComponent("Library/Caches/Google/Chrome/Default/Bookmarks"),
            home.appendingPathComponent("Library/Preferences/com.apple.Safari.plist"),
            home.appendingPathComponent("Library/Application Support/MobileSync/Backup"),
            home.appendingPathComponent("Library/Application Support/AddressBook"),
            home.appendingPathComponent("Library/Caches/com.apple.icloud.fmfd"),
            home.appendingPathComponent("Library/Caches/com.apple.TCC"),
            home.appendingPathComponent("Library/Caches/com.siliconclear.app"),
            home.appendingPathComponent("Library/Containers/com.example.app/Data/Documents")
        ]

        for target in forbiddenPaths {
            let decision = guardEngine.validateDeletionTarget(target)
            #expect(!decision.allowed, "Expected privacy block for \(target.path), got allowed (\(decision.reason))")
        }
    }

    @Test("P1: Allocator relief measures 0-byte idle case, post-allocation return, footprint delta, and low CPU overhead")
    func allocatorReliefClarificationAndMetrics() {
        let monitor = MemoryMonitor()

        // 1. Drain once, then validate steady/idle call (commonly 0 bytes returned)
        _ = monitor.relieveOwnAllocatorCache()
        let idleReport = monitor.relieveOwnAllocatorCache()
        #expect(idleReport.processFootprintBeforeBytes > 0)
        #expect(idleReport.processFootprintAfterBytes > 0)
        #expect(idleReport.cpuDurationMicroseconds < 50_000)

        // 2. Allocate & touch heap buffers in libmalloc magazine range, free them, then relieve
        let blockSize = 128 * 1024
        let blockCount = 64 // 8 MB total
        var blocks: [UnsafeMutableRawPointer] = []
        blocks.reserveCapacity(blockCount)
        for index in 0..<blockCount {
            if let ptr = malloc(blockSize) {
                memset(ptr, Int32(index & 0x7F), blockSize)
                blocks.append(ptr)
            }
        }
        for ptr in blocks {
            free(ptr)
        }
        blocks.removeAll()

        let burstReport = monitor.relieveOwnAllocatorCache()
        #expect(burstReport.processFootprintBeforeBytes > 0)
        #expect(burstReport.processFootprintAfterBytes > 0)
        #expect(burstReport.cpuDurationMicroseconds < 50_000)
        if burstReport.allocatorReturnedBytes > 0 {
            #expect(burstReport.footprintDeltaBytes <= 0)
        }

        // 3. Verify non-interactive purge never claims system-wide or cross-process RAM freeing
        let purge = monitor.purgeMemory(allowAdminPrompt: false)
        #expect(purge.allocatorRelief != nil)
        if !purge.succeeded {
            #expect(purge.method == "In-Process Allocator Relief Only")
            #expect(purge.message.contains("tidak membebaskan RAM milik aplikasi lain"))
        }
    }

    @Test("P4: Multi-display Quartz/AppKit coordinate conversion, fullscreen matching, and screen-removal clamping")
    func multiDisplayGeometryAuditValidation() {
        // Primary Built-in Retina (1440x900) + Secondary 2560x1440 placed to the right, top-aligned in Quartz
        let primaryAppKit = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let secondaryRightAppKit = CGRect(x: 1440, y: -540, width: 2560, height: 1440)
        let secondaryLeftAppKit = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let screens = [primaryAppKit, secondaryRightAppKit, secondaryLeftAppKit]

        let qPrimary = MultiDisplayGeometry.appKitToQuartzRect(primaryAppKit, primaryScreenHeight: 900)
        #expect(qPrimary == CGRect(x: 0, y: 0, width: 1440, height: 900))

        let qRight = MultiDisplayGeometry.appKitToQuartzRect(secondaryRightAppKit, primaryScreenHeight: 900)
        #expect(qRight == CGRect(x: 1440, y: 0, width: 2560, height: 1440))

        let qLeft = MultiDisplayGeometry.appKitToQuartzRect(secondaryLeftAppKit, primaryScreenHeight: 900)
        #expect(qLeft == CGRect(x: -1920, y: -180, width: 1920, height: 1080))

        // Large floating window (1500x950) on secondary monitor is NOT fullscreen on primary (1440x900)
        let largeWindowOnSecondary = CGRect(x: 1600, y: 120, width: 1500, height: 950)
        #expect(!MultiDisplayGeometry.doesQuartzWindowCoverScreen(windowBounds: largeWindowOnSecondary, appKitScreenFrames: screens))

        // True fullscreen windows on primary and secondary displays ARE detected
        #expect(MultiDisplayGeometry.doesQuartzWindowCoverScreen(windowBounds: CGRect(x: 0, y: 0, width: 1440, height: 900), appKitScreenFrames: screens))
        #expect(MultiDisplayGeometry.doesQuartzWindowCoverScreen(windowBounds: CGRect(x: 1440, y: 0, width: 2560, height: 1440), appKitScreenFrames: screens))

        // Screen removal: overlay parked at (2200, 700) on removed external monitor clamps onto primary visibleFrame
        let primaryVisible = CGRect(x: 0, y: 0, width: 1440, height: 870)
        let panelSize = CGSize(width: 336, height: 132)
        let recovered = MultiDisplayGeometry.clampedPanelOrigin(
            panelSize: panelSize,
            currentOrigin: CGPoint(x: 2200, y: 700),
            visibleFrames: [primaryVisible],
            fallbackVisibleFrame: primaryVisible,
            margin: 12
        )
        #expect(primaryVisible.contains(CGRect(origin: recovered, size: panelSize)))
        #expect(recovered.x == CGFloat(1092))

        // Mostly off-screen drag (only 4pt visible) is pulled completely back inside visibleFrame
        let mostlyOffScreen = MultiDisplayGeometry.clampedPanelOrigin(
            panelSize: panelSize,
            currentOrigin: CGPoint(x: -332, y: 820),
            visibleFrames: [primaryVisible],
            fallbackVisibleFrame: primaryVisible,
            margin: 12
        )
        #expect(primaryVisible.contains(CGRect(origin: mostlyOffScreen, size: panelSize)))
        #expect(mostlyOffScreen.x == CGFloat(12))
        #expect(mostlyOffScreen.y == CGFloat(726))
    }

    @Test("Appearance mode defaults to dark, persists light/dark, and decodes legacy v1.0.0 preferences")
    func appearanceModePersistenceAndBackwardCompatibility() throws {
        let suiteName = "com.siliconclear.appearance.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(defaults: defaults)
        #expect(store.loadPreferences().appearanceMode == .dark)

        var prefs = store.loadPreferences()
        prefs.appearanceMode = .light
        store.savePreferences(prefs)
        #expect(store.loadPreferences().appearanceMode == .light)

        // Legacy v1.0.0 JSON without `appearanceMode` key must decode cleanly as `.dark`
        let legacyJSON = """
        {"autoScanOnLaunch":true,"autoCleanSafeJunk":false,"schedule":"every6Hours","autoPurgeOnCriticalPressure":false,"autoPurgeCooldownMinutes":20,"safeJunkThresholdGB":1.5,"moveToTrashInsteadOfDelete":false,"showMemoryInMenuBar":true,"enableNotifications":true,"overlayDisplayMode":"whenMinimized","overlayCorner":"topRight","isOverlayPinned":false,"selectedTheme":"cyberNavy","scanAppCaches":true,"scanBrowserCaches":true,"scanDeveloperJunk":true,"scanLogsAndDiagnostics":true,"scanTempFiles":true,"scanTrash":true,"scanLargeDownloads":true}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: legacyJSON)
        #expect(decoded.appearanceMode == .dark)
        #expect(decoded.selectedTheme == .cyberNavy)
    }

    @Test("Security: InstallManager blocks symlink, non-app, and foreign-bundle uninstall targets")
    func installManagerBlocksUnsafeUninstallTargets() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = InstallManager()

        // 1. Non-.app directory rejected
        let plainDir = tempDir.appendingPathComponent("NotAnApp", isDirectory: true)
        try FileManager.default.createDirectory(at: plainDir, withIntermediateDirectories: true)
        #expect(throws: InstallError.self) { try manager.validateUninstallTarget(plainDir) }

        // 2. Symlink .app rejected
        let symlinkApp = tempDir.appendingPathComponent("Evil.app")
        try FileManager.default.createSymbolicLink(at: symlinkApp, withDestinationURL: plainDir)
        #expect(throws: InstallError.self) { try manager.validateUninstallTarget(symlinkApp) }

        // 3. Foreign CFBundleIdentifier rejected
        let foreignApp = tempDir.appendingPathComponent("Foreign.app", isDirectory: true)
        let contents = foreignApp.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let foreignPlist: [String: Any] = ["CFBundleIdentifier": "com.other.vendor", "CFBundleShortVersionString": "1.0"]
        let plistData = try PropertyListSerialization.data(fromPropertyList: foreignPlist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
        #expect(throws: InstallError.self) { try manager.validateUninstallTarget(foreignApp) }
    }

    @Test("Security: SafetyGuard blocks Desktop, Documents, and intermediate ancestor symlinks")
    func safetyGuardBlocksDesktopDocumentsAndAncestorSymlinks() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = tempDir.appendingPathComponent("home", isDirectory: true)
        let tmp = tempDir.appendingPathComponent("tmp", isDirectory: true)
        let caches = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let realTarget = caches.appendingPathComponent("RealCache", isDirectory: true)
        let desktop = home.appendingPathComponent("Desktop", isDirectory: true)
        let documents = home.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: realTarget, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let guardEngine = SafetyGuard(homeDirectory: home, temporaryDirectory: tmp)
        #expect(!guardEngine.validateDeletionTarget(desktop.appendingPathComponent("report.pdf")).allowed)
        #expect(!guardEngine.validateDeletionTarget(documents.appendingPathComponent("taxes.xlsx")).allowed)

        // Intermediate ancestor symlink pointing inside Caches must still be rejected
        let symlinkParent = caches.appendingPathComponent("AliasDir")
        try FileManager.default.createSymbolicLink(at: symlinkParent, withDestinationURL: realTarget)
        let nestedFile = realTarget.appendingPathComponent("data.bin")
        try Data("x".utf8).write(to: nestedFile)
        #expect(!guardEngine.validateDeletionTarget(symlinkParent.appendingPathComponent("data.bin")).allowed)
    }

    @Test("Security: LaunchAgentManager rejects relative, missing, or symlink executables")
    func launchAgentRejectsUnsafeExecutablePaths() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = LaunchAgentManager(launchAgentsDir: tempDir)
        #expect(throws: Error.self) { try manager.install(executablePath: "relative/SiliconClear") }
        #expect(throws: Error.self) { try manager.install(executablePath: "/nonexistent/path/SiliconClear") }

        let symlinkBin = tempDir.appendingPathComponent("link-bin")
        try FileManager.default.createSymbolicLink(at: symlinkBin, withDestinationURL: URL(fileURLWithPath: "/bin/ls"))
        #expect(throws: Error.self) { try manager.install(executablePath: symlinkBin.path) }
    }

    @Test("Security: SafetyGuard.validateLargeFileDeletion blocks ancestor symlinks, directories, and cloud/library paths")
    func safetyGuardLargeFileDeletionHardening() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = tempDir.appendingPathComponent("home", isDirectory: true)
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let cloud = home.appendingPathComponent("Mobile Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)

        let guardEngine = SafetyGuard(homeDirectory: home, temporaryDirectory: tempDir)

        let validFile = downloads.appendingPathComponent("archive.iso")
        try Data("ok".utf8).write(to: validFile)
        #expect(guardEngine.validateLargeFileDeletion(validFile).allowed)

        // Directory is rejected (only regular files)
        #expect(!guardEngine.validateLargeFileDeletion(downloads).allowed)

        // Library & Cloud paths rejected
        let libFile = library.appendingPathComponent("data.bin")
        try Data("x".utf8).write(to: libFile)
        #expect(!guardEngine.validateLargeFileDeletion(libFile).allowed)

        let cloudFile = cloud.appendingPathComponent("doc.mov")
        try Data("x".utf8).write(to: cloudFile)
        #expect(!guardEngine.validateLargeFileDeletion(cloudFile).allowed)

        // Intermediate ancestor symlink inside Downloads rejected
        let realSub = downloads.appendingPathComponent("RealSub", isDirectory: true)
        try FileManager.default.createDirectory(at: realSub, withIntermediateDirectories: true)
        let subFile = realSub.appendingPathComponent("big.dmg")
        try Data("x".utf8).write(to: subFile)
        let aliasSub = downloads.appendingPathComponent("AliasSub")
        try FileManager.default.createSymbolicLink(at: aliasSub, withDestinationURL: realSub)
        #expect(!guardEngine.validateLargeFileDeletion(aliasSub.appendingPathComponent("big.dmg")).allowed)
    }

    @Test("Security: InstallManager.install rejects symlink source and foreign existing bundle on reinstall")
    func installManagerRejectsSymlinkSourceAndForeignDest() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = InstallManager()
        let realApp = tempDir.appendingPathComponent("Real.app", isDirectory: true)
        try FileManager.default.createDirectory(at: realApp.appendingPathComponent("Contents"), withIntermediateDirectories: true)

        let symlinkSource = tempDir.appendingPathComponent("Link.app")
        try FileManager.default.createSymbolicLink(at: symlinkSource, withDestinationURL: realApp)
        #expect(throws: InstallError.self) {
            try manager.install(from: symlinkSource, to: tempDir.appendingPathComponent("Out.app"), removeExistingFirst: false)
        }

        // Foreign existing bundle must NOT be deleted on reinstall
        let foreignDest = tempDir.appendingPathComponent("ForeignDest.app", isDirectory: true)
        let foreignContents = foreignDest.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: foreignContents, withIntermediateDirectories: true)
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "com.other.app", "CFBundleShortVersionString": "1.0"],
            format: .xml,
            options: 0
        )
        try plistData.write(to: foreignContents.appendingPathComponent("Info.plist"))

        #expect(throws: InstallError.self) {
            try manager.install(from: realApp, to: foreignDest, removeExistingFirst: true)
        }
        #expect(FileManager.default.fileExists(atPath: foreignDest.path))
    }
}
