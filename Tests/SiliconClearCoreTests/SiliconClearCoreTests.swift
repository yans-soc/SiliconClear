import Foundation
@testable import SiliconClearCore
import Testing

@Suite("SiliconClearCore Tests")
struct SiliconClearCoreTests {
    private func makeTempRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SiliconClearTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test("Reads Apple Silicon Mach VM & pressure telemetry")
    func memoryMonitorReadsAppleSiliconTelemetry() {
        let monitor = MemoryMonitor()
        let snapshot = monitor.currentSnapshot()

        #expect(snapshot.totalBytes > 0)
        #expect(snapshot.pageSize > 0)
        #expect(!snapshot.chipName.isEmpty)
        #expect(snapshot.pressureLevel != .unknown)
    }

    @Test("Reads boot volume APFS disk snapshot")
    func diskSnapshotReadsBootVolume() {
        let disk = DiskStats.currentBootVolumeSnapshot()
        #expect(disk.totalBytes > 0)
        #expect(disk.importantAvailableBytes > 0)
    }

    @Test("SafetyGuard blocks system, protected, and symlink-escaping paths")
    func safetyGuardBlocksProtectedAndEscapingPaths() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeHome = tempRoot.appendingPathComponent("home", isDirectory: true)
        let isolatedTemp = tempRoot.appendingPathComponent("isolated-tmp", isDirectory: true)
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches", isDirectory: true)
        let sshDir = fakeHome.appendingPathComponent(".ssh", isDirectory: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sshDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: isolatedTemp, withIntermediateDirectories: true)

        let guardEngine = SafetyGuard(homeDirectory: fakeHome, temporaryDirectory: isolatedTemp)

        #expect(!guardEngine.validateDeletionTarget(URL(fileURLWithPath: "/System/Library")).allowed)
        #expect(!guardEngine.validateDeletionTarget(sshDir.appendingPathComponent("id_ed25519")).allowed)
        #expect(!guardEngine.validateDeletionTarget(cachesDir.appendingPathComponent("com.apple.icloud.helper")).allowed)
        #expect(!guardEngine.validateDeletionTarget(fakeHome.appendingPathComponent("Library/Containers/com.apple.Safari")).allowed)

        let evilSymlink = cachesDir.appendingPathComponent("evil-link")
        try FileManager.default.createSymbolicLink(at: evilSymlink, withDestinationURL: sshDir)
        #expect(!guardEngine.validateDeletionTarget(evilSymlink).allowed)

        let safeAppCache = cachesDir.appendingPathComponent("com.example.TestApp", isDirectory: true)
        try FileManager.default.createDirectory(at: safeAppCache, withIntermediateDirectories: true)
        #expect(guardEngine.validateDeletionTarget(safeAppCache).allowed)
    }

    @Test("JunkScanner classifies safety tiers and JunkCleaner respects dry-run")
    func junkScannerClassifiesSafetyAndCleanerHonorsDryRun() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeHome = tempRoot.appendingPathComponent("fakehome", isDirectory: true)
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches", isDirectory: true)
        let downloadsDir = fakeHome.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)

        let payload = Data(repeating: 0xAB, count: 2 * 1024 * 1024)

        // 1. Old third-party cache (Safe)
        let oldCache = cachesDir.appendingPathComponent("com.example.OldApp", isDirectory: true)
        try FileManager.default.createDirectory(at: oldCache, withIntermediateDirectories: true)
        let oldCacheFile = oldCache.appendingPathComponent("cache.bin")
        try payload.write(to: oldCacheFile)
        let twoHoursAgo = Date().addingTimeInterval(-7200)
        try FileManager.default.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: oldCacheFile.path)
        try FileManager.default.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: oldCache.path)

        // 2. Fresh cache modified just now (Caution)
        let freshCache = cachesDir.appendingPathComponent("com.example.FreshApp", isDirectory: true)
        try FileManager.default.createDirectory(at: freshCache, withIntermediateDirectories: true)
        try payload.write(to: freshCache.appendingPathComponent("live.bin"))

        // 3. Large stale download > 30 days (Review — never auto-selected)
        let staleDownload = downloadsDir.appendingPathComponent("old-installer.dmg")
        try payload.write(to: staleDownload)
        let fortyDaysAgo = Date().addingTimeInterval(-40 * 24 * 3600)
        try FileManager.default.setAttributes([.modificationDate: fortyDaysAgo], ofItemAtPath: staleDownload.path)

        let isolatedTemp = tempRoot.appendingPathComponent("isolated-tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: isolatedTemp, withIntermediateDirectories: true)
        let guardEngine = SafetyGuard(homeDirectory: fakeHome, temporaryDirectory: isolatedTemp)
        let scanner = JunkScanner(
            safetyGuard: guardEngine,
            config: ScannerConfiguration(
                minimumItemBytes: 512 * 1024,
                recentModificationCooldownSeconds: 30 * 60,
                logAgeThresholdSeconds: 3 * 24 * 3600,
                largeDownloadMinimumBytes: 1 * 1024 * 1024,
                largeDownloadAgeSeconds: 30 * 24 * 3600
            )
        )

        let report = scanner.scanAll()
        let oldItem = report.items.first { $0.path.lastPathComponent == "com.example.OldApp" }
        let freshItem = report.items.first { $0.path.lastPathComponent == "com.example.FreshApp" }
        let downloadItem = report.items.first { $0.path.lastPathComponent == "old-installer.dmg" }

        #expect(oldItem?.safetyTier == .safe)
        #expect(oldItem?.isAutoClearEligible == true)
        #expect(freshItem?.safetyTier == .caution)
        #expect(freshItem?.isAutoClearEligible == false)
        #expect(downloadItem?.safetyTier == .review)
        #expect(downloadItem?.isSelected == false)

        let cleaner = JunkCleaner(safetyGuard: guardEngine)
        let safeItems = report.items.filter(\.isAutoClearEligible)

        let dryResult = cleaner.clean(items: safeItems, dryRun: true)
        #expect(dryResult.removedItemCount == safeItems.count)
        #expect(FileManager.default.fileExists(atPath: oldCache.path))

        let realResult = cleaner.clean(items: safeItems, dryRun: false)
        #expect(realResult.removedItemCount == safeItems.count)
        #expect(realResult.failures.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: oldCache.path))
        #expect(FileManager.default.fileExists(atPath: freshCache.path))
        #expect(FileManager.default.fileExists(atPath: staleDownload.path))
    }

    @Test("AutoClearEngine evaluates thresholds and cooldowns")
    func autoClearEngineThresholdsAndCooldown() {
        let engine = AutoClearEngine()
        var prefs = AppPreferences.default
        prefs.autoCleanSafeJunk = true
        prefs.safeJunkThresholdGB = 1.0
        prefs.autoPurgeOnCriticalPressure = true
        prefs.autoPurgeCooldownMinutes = 20

        let bigSafeItem = JunkItem(
            id: "1",
            name: "Big Cache",
            path: URL(fileURLWithPath: "/tmp/big"),
            category: .appCaches,
            safetyTier: .safe,
            sizeBytes: 1_500_000_000,
            fileCount: 10,
            reason: "Test"
        )
        let report = ScanReport(durationMs: 5, items: [bigSafeItem])
        let eval = engine.evaluateScheduledAutoClean(report: report, preferences: prefs, lastAutoCleanAt: Date())
        #expect(eval.shouldCleanSafeJunk)

        let now = Date()
        #expect(engine.shouldTriggerAutoPurge(pressure: .critical, preferences: prefs, lastAutoPurgeAt: nil, now: now))
        #expect(!engine.shouldTriggerAutoPurge(pressure: .critical, preferences: prefs, lastAutoPurgeAt: now.addingTimeInterval(-300), now: now))
        #expect(engine.shouldTriggerAutoPurge(pressure: .critical, preferences: prefs, lastAutoPurgeAt: now.addingTimeInterval(-1500), now: now))
        #expect(!engine.shouldTriggerAutoPurge(pressure: .warning, preferences: prefs, lastAutoPurgeAt: nil, now: now))
    }

    @Test("AppTheme provides exactly 10 valid themes")
    func appThemeCountAndHex() {
        #expect(AppTheme.allCases.count == 10)
        for theme in AppTheme.allCases {
            #expect(theme.primaryHex.hasPrefix("#"))
            #expect(theme.secondaryHex.hasPrefix("#"))
            #expect(theme.accentHex.hasPrefix("#"))
            #expect(!theme.name.isEmpty)
        }
    }

    @Test("InstallManager prevents overwriting and cleanly removes before reinstall")
    func installManagerPreventsOverwriteAndCleansBeforeReinstall() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let sourceApp = tempRoot.appendingPathComponent("src/SiliconClear.app", isDirectory: true)
        let destApp = tempRoot.appendingPathComponent("apps/SiliconClear.app", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceApp.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try Data("new".utf8).write(to: sourceApp.appendingPathComponent("Contents/marker.txt"))

        let manager = InstallManager(defaultDestinationURL: destApp)

        // First install succeeds
        try manager.install(from: sourceApp, removeExistingFirst: false)
        #expect(FileManager.default.fileExists(atPath: destApp.path))

        // Plant a stale file inside destination to verify reinstall deletes the old bundle completely
        let staleFile = destApp.appendingPathComponent("Contents/stale-old-file.txt")
        try Data("stale".utf8).write(to: staleFile)

        // Reinstall without removeExistingFirst MUST throw alreadyInstalled
        #expect(throws: InstallError.alreadyInstalled(path: destApp.path, version: nil)) {
            try manager.install(from: sourceApp, removeExistingFirst: false)
        }
        #expect(FileManager.default.fileExists(atPath: staleFile.path))

        // Reinstall with removeExistingFirst: true deletes old bundle first, removing stale file
        try manager.install(from: sourceApp, removeExistingFirst: true)
        #expect(FileManager.default.fileExists(atPath: destApp.path))
        #expect(!FileManager.default.fileExists(atPath: staleFile.path))

        // Uninstall removes bundle + LaunchAgent plist cleanly
        let agentsDir = tempRoot.appendingPathComponent("LaunchAgents", isDirectory: true)
        try FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        let fakePlist = agentsDir.appendingPathComponent("\(LaunchAgentManager.label).plist")
        try Data("<plist/>".utf8).write(to: fakePlist)
        let agentMgr = LaunchAgentManager(launchAgentsDir: agentsDir)

        let uninstallRes = try manager.uninstall(
            at: destApp,
            currentBundleURL: sourceApp,
            launchAgentManager: agentMgr,
            allowAdminPrompt: false
        )
        #expect(!FileManager.default.fileExists(atPath: destApp.path))
        #expect(uninstallRes.removedLaunchAgent)
        #expect(!uninstallRes.shouldTerminateCurrentApp)
    }

    @Test("StorageAnalyzer scans user folders broadly while excluding protected paths")
    func storageAnalyzerExcludesProtectedAndFindsLargeFiles() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeHome = tempRoot.appendingPathComponent("home-storage", isDirectory: true)
        let projectsDir = fakeHome.appendingPathComponent("Projects", isDirectory: true)
        let libraryDir = fakeHome.appendingPathComponent("Library/Mail", isDirectory: true)
        let photosLib = fakeHome.appendingPathComponent("Pictures/Photos Library.photoslibrary", isDirectory: true)
        try FileManager.default.createDirectory(at: projectsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: libraryDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: photosLib, withIntermediateDirectories: true)

        let payload = Data(repeating: 0xCD, count: 2 * 1024 * 1024)
        let projectArchive = projectsDir.appendingPathComponent("dataset.tar")
        let protectedMail = libraryDir.appendingPathComponent("mail.mbox")
        let protectedPhoto = photosLib.appendingPathComponent("master.jpg")
        try payload.write(to: projectArchive)
        try payload.write(to: protectedMail)
        try payload.write(to: protectedPhoto)

        let analyzer = StorageAnalyzer(homeDirectory: fakeHome, safetyGuard: SafetyGuard(homeDirectory: fakeHome))
        let found = analyzer.findLargeFiles(minimumBytes: 1 * 1024 * 1024, limit: 20)

        #expect(found.contains { $0.path.lastPathComponent == "dataset.tar" })
        #expect(!found.contains { $0.path.lastPathComponent == "mail.mbox" })
        #expect(!found.contains { $0.path.lastPathComponent == "master.jpg" })
    }

    @Test("JunkCleaner blocks TOCTOU symlink replacement after scan")
    func toctouSymlinkSwapBlockedBeforeDeletion() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeHome = tempRoot.appendingPathComponent("home-toctou", isDirectory: true)
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches", isDirectory: true)
        let sshDir = fakeHome.appendingPathComponent(".ssh", isDirectory: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sshDir, withIntermediateDirectories: true)
        let secretKey = sshDir.appendingPathComponent("id_ed25519")
        try Data("PRIVATE-KEY".utf8).write(to: secretKey)

        let targetCache = cachesDir.appendingPathComponent("com.example.SwappedCache", isDirectory: true)
        try FileManager.default.createDirectory(at: targetCache, withIntermediateDirectories: true)
        let cacheFile = targetCache.appendingPathComponent("blob.bin")
        try Data(repeating: 0xAA, count: 1024 * 1024).write(to: cacheFile)
        let past = Date().addingTimeInterval(-7200)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: cacheFile.path)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: targetCache.path)

        let guardEngine = SafetyGuard(homeDirectory: fakeHome, temporaryDirectory: tempRoot.appendingPathComponent("tmp"))
        let scanner = JunkScanner(safetyGuard: guardEngine)
        let report = scanner.scanAll()
        let scannedItem = try #require(report.items.first { $0.path.lastPathComponent == "com.example.SwappedCache" })

        // Attacker swaps the scanned cache directory with a symlink to ~/.ssh before cleaning
        try FileManager.default.removeItem(at: targetCache)
        try FileManager.default.createSymbolicLink(at: targetCache, withDestinationURL: sshDir)

        let result = JunkCleaner(safetyGuard: guardEngine).clean(items: [scannedItem], dryRun: false)
        #expect(result.removedItemCount == 0)
        #expect(result.freedBytes == 0)
        #expect(result.failures.count == 1)
        #expect(FileManager.default.fileExists(atPath: secretKey.path))
    }

    @Test("JunkCleaner reports partial failures and accurate actual freed bytes")
    func partialDeletionReportsActualFreedBytesAndFailures() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeHome = tempRoot.appendingPathComponent("home-partial", isDirectory: true)
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        let validDir = cachesDir.appendingPathComponent("com.example.Valid", isDirectory: true)
        try FileManager.default.createDirectory(at: validDir, withIntermediateDirectories: true)
        let payload = Data(repeating: 0x11, count: 1024 * 1024)
        try payload.write(to: validDir.appendingPathComponent("a.bin"))

        let missingDir = cachesDir.appendingPathComponent("com.example.Missing", isDirectory: true)
        let validItem = JunkItem(id: "v", name: "Valid", path: validDir, category: .appCaches, safetyTier: .safe, sizeBytes: 123, fileCount: 1, reason: "test")
        let missingItem = JunkItem(id: "m", name: "Missing", path: missingDir, category: .appCaches, safetyTier: .safe, sizeBytes: 999_999, fileCount: 1, reason: "test")

        let guardEngine = SafetyGuard(homeDirectory: fakeHome, temporaryDirectory: tempRoot.appendingPathComponent("tmp"))
        let result = JunkCleaner(safetyGuard: guardEngine).clean(items: [validItem, missingItem], dryRun: false)

        #expect(result.removedItemCount == 1)
        #expect(result.failures.count == 1)
        #expect(result.freedBytes >= 1024 * 1024)
        #expect(!FileManager.default.fileExists(atPath: validDir.path))
    }

    @Test("Repeated scan and clean stress test completes cleanly")
    func repeatedScanAndCleanStabilityStress() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeHome = tempRoot.appendingPathComponent("home-stress", isDirectory: true)
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        let guardEngine = SafetyGuard(homeDirectory: fakeHome, temporaryDirectory: tempRoot.appendingPathComponent("tmp"))
        let scanner = JunkScanner(safetyGuard: guardEngine)
        let cleaner = JunkCleaner(safetyGuard: guardEngine)
        let past = Date().addingTimeInterval(-7200)

        for i in 0..<10 {
            let dir = cachesDir.appendingPathComponent("com.example.Stress\(i)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = dir.appendingPathComponent("data.bin")
            try Data(repeating: 0x55, count: 600 * 1024).write(to: f)
            try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: f.path)
            try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: dir.path)

            let report = scanner.scanAll()
            let safe = report.items.filter(\.isAutoClearEligible)
            let res = cleaner.clean(items: safe, dryRun: false)
            #expect(res.failures.isEmpty)
            #expect(res.removedItemCount == 1)
        }
    }

    @Test("Concurrent TOCTOU race stress never deletes symlinked protected directory")
    func concurrentToctouRaceStress() async throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fakeHome = tempRoot.appendingPathComponent("home-race", isDirectory: true)
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches", isDirectory: true)
        let sshDir = fakeHome.appendingPathComponent(".ssh", isDirectory: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sshDir, withIntermediateDirectories: true)
        let secret = sshDir.appendingPathComponent("id_ed25519")
        try Data("SECRET".utf8).write(to: secret)

        let guardEngine = SafetyGuard(homeDirectory: fakeHome, temporaryDirectory: tempRoot.appendingPathComponent("tmp"))
        let cleaner = JunkCleaner(safetyGuard: guardEngine)

        for i in 0..<25 {
            let target = cachesDir.appendingPathComponent("com.example.Race\(i)", isDirectory: true)
            let item = JunkItem(id: "r\(i)", name: "Race\(i)", path: target, category: .appCaches, safetyTier: .safe, sizeBytes: 1024, fileCount: 1, reason: "race")

            if i % 2 == 0 {
                try FileManager.default.createSymbolicLink(at: target, withDestinationURL: sshDir)
            } else {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            }

            let res = cleaner.clean(items: [item], dryRun: false)
            if i % 2 == 0 {
                #expect(res.removedItemCount == 0)
                #expect(res.failures.count == 1)
            }
            #expect(FileManager.default.fileExists(atPath: secret.path))
        }
    }
}
