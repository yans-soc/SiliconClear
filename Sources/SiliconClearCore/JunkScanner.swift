import Foundation

public struct ScannerConfiguration: Sendable {
    public let minimumItemBytes: UInt64
    public let recentModificationCooldownSeconds: TimeInterval
    public let logAgeThresholdSeconds: TimeInterval
    public let largeDownloadMinimumBytes: UInt64
    public let largeDownloadAgeSeconds: TimeInterval

    public init(
        minimumItemBytes: UInt64 = 512 * 1024, // 512 KB noise floor
        recentModificationCooldownSeconds: TimeInterval = 30 * 60, // 30 min
        logAgeThresholdSeconds: TimeInterval = 3 * 24 * 3600, // 3 days
        largeDownloadMinimumBytes: UInt64 = 100 * 1024 * 1024, // 100 MB
        largeDownloadAgeSeconds: TimeInterval = 30 * 24 * 3600 // 30 days
    ) {
        self.minimumItemBytes = minimumItemBytes
        self.recentModificationCooldownSeconds = recentModificationCooldownSeconds
        self.logAgeThresholdSeconds = logAgeThresholdSeconds
        self.largeDownloadMinimumBytes = largeDownloadMinimumBytes
        self.largeDownloadAgeSeconds = largeDownloadAgeSeconds
    }
}

public final class JunkScanner: @unchecked Sendable {
    private let fileManager: FileManager
    private let safetyGuard: SafetyGuard
    private let config: ScannerConfiguration

    public init(
        fileManager: FileManager = .default,
        safetyGuard: SafetyGuard = SafetyGuard(),
        config: ScannerConfiguration = ScannerConfiguration()
    ) {
        self.fileManager = fileManager
        self.safetyGuard = safetyGuard
        self.config = config
    }

    public func scanAll(preferences: AppPreferences = .default) -> ScanReport {
        let start = DispatchTime.now()
        let runningApps = safetyGuard.runningApplicationNamesByBundleID()
        let home = safetyGuard.homeDirectory

        var items: [JunkItem] = []
        if preferences.scanAppCaches {
            items.append(contentsOf: scanUserAppCaches(home: home, runningApps: runningApps))
            items.append(contentsOf: scanContainerAndSavedStateCaches(home: home, runningApps: runningApps))
        }
        if preferences.scanBrowserCaches {
            items.append(contentsOf: scanBrowserCaches(home: home, runningApps: runningApps))
        }
        if preferences.scanDeveloperJunk {
            items.append(contentsOf: scanDeveloperJunk(home: home, runningApps: runningApps))
        }
        if preferences.scanLogsAndDiagnostics {
            items.append(contentsOf: scanLogsAndCrashReports(home: home))
        }
        if preferences.scanTempFiles {
            items.append(contentsOf: scanTemporaryFiles())
        }
        if preferences.scanTrash {
            items.append(contentsOf: scanTrash(home: home))
        }
        if preferences.scanLargeDownloads {
            items.append(contentsOf: scanLargeStaleDownloads(home: home))
        }

        let sorted = items.sorted {
            if $0.safetyTier != $1.safetyTier {
                return $0.safetyTier < $1.safetyTier
            }
            return $0.sizeBytes > $1.sizeBytes
        }

        let elapsedNs = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
        let durationMs = Int(elapsedNs / 1_000_000)
        return ScanReport(scannedAt: Date(), durationMs: durationMs, items: sorted)
    }

    // MARK: - App Caches

    private func scanUserAppCaches(home: URL, runningApps: [String: String]) -> [JunkItem] {
        let cachesDir = home.appendingPathComponent("Library/Caches", isDirectory: true)
        guard let children = contentsOfDirectory(cachesDir) else { return [] }

        // Dedicated scanners handle Homebrew, SwiftPM, browsers, etc. with richer rules.
        let specializedNames: Set<String> = [
            "Homebrew",
            "org.swift.swiftpm",
            "com.apple.Safari",
            "Google",
            "Firefox",
            "BraveSoftware",
            "Microsoft Edge",
            "Arc",
            "company.thebrowser.Browser"
        ]

        var found: [JunkItem] = []
        let now = Date()

        for url in children {
            let folderName = url.lastPathComponent
            if specializedNames.contains(folderName) { continue }
            if safetyGuard.isProtectedAppCacheName(folderName) { continue }
            guard safetyGuard.validateDeletionTarget(url).allowed else { continue }

            let metrics = measureDirectoryOrFile(url)
            guard metrics.bytes >= config.minimumItemBytes else { continue }

            let runningName = matchingRunningAppName(forCacheName: folderName, runningApps: runningApps)
            let isRecentlyModified = now.timeIntervalSince(metrics.latestModified) < config.recentModificationCooldownSeconds
            let heavyToolchainCaches: Set<String> = ["ms-playwright", "puppeteer", "huggingface", "ollama", "whisper"]

            let tier: SafetyTier
            let reason: String
            if heavyToolchainCaches.contains(folderName.lowercased()) {
                tier = .review
                reason = "Runtime/model cache (\(folderName)) — review manual sebelum hapus agar tidak unduh ulang besar."
            } else if let runningName {
                tier = .caution
                reason = "\(runningName) sedang berjalan — aman dibersihkan saat app ditutup."
            } else if isRecentlyModified {
                tier = .caution
                reason = "Cache baru dipakai (< 30 menit lalu) — tunggu sebentar atau cek manual."
            } else {
                tier = .safe
                reason = "Cache aplikasi pihak ketiga yang tidak aktif."
            }

            found.append(
                JunkItem(
                    id: "cache:\(url.path)",
                    name: folderName,
                    path: url,
                    category: .appCaches,
                    safetyTier: tier,
                    sizeBytes: metrics.bytes,
                    fileCount: metrics.fileCount,
                    reason: reason,
                    runningAppName: runningName
                )
            )
        }
        return found
    }

    // MARK: - Container Caches & Saved Application State

    private func scanContainerAndSavedStateCaches(home: URL, runningApps: [String: String]) -> [JunkItem] {
        var found: [JunkItem] = []
        let now = Date()

        // 1. Third-party sandboxed app caches inside ~/Library/Containers/*/Data/Library/Caches
        let containersDir = home.appendingPathComponent("Library/Containers", isDirectory: true)
        if let containers = contentsOfDirectory(containersDir) {
            for container in containers {
                let bundleName = container.lastPathComponent
                if bundleName.lowercased() == "com.apple.safari" { continue } // handled by browser scanner
                if safetyGuard.isProtectedAppCacheName(bundleName) { continue }

                let cacheURL = container.appendingPathComponent("Data/Library/Caches", isDirectory: true)
                guard fileManager.fileExists(atPath: cacheURL.path),
                      safetyGuard.validateDeletionTarget(cacheURL).allowed else { continue }

                let metrics = measureDirectoryOrFile(cacheURL)
                guard metrics.bytes >= config.minimumItemBytes else { continue }

                let runningName = matchingRunningAppName(forCacheName: bundleName, runningApps: runningApps)
                let recent = now.timeIntervalSince(metrics.latestModified) < config.recentModificationCooldownSeconds
                let tier: SafetyTier = (runningName != nil || recent) ? .caution : .safe
                let reason = runningName.map { "\($0) sedang berjalan — aman dibersihkan saat app ditutup." }
                    ?? (recent ? "Cache container baru dipakai (< 30 menit lalu)." : "Cache aplikasi sandboxed di ~/Library/Containers.")

                found.append(
                    JunkItem(
                        id: "container:\(cacheURL.path)",
                        name: "Container Cache: \(bundleName)",
                        path: cacheURL,
                        category: .appCaches,
                        safetyTier: tier,
                        sizeBytes: metrics.bytes,
                        fileCount: metrics.fileCount,
                        reason: reason,
                        runningAppName: runningName
                    )
                )
            }
        }

        // 2. Old Saved Application State (> 14 days, non-running)
        let savedStateDir = home.appendingPathComponent("Library/Saved Application State", isDirectory: true)
        if let states = contentsOfDirectory(savedStateDir) {
            for stateURL in states {
                let bundleName = stateURL.lastPathComponent.replacingOccurrences(of: ".savedState", with: "")
                if safetyGuard.isProtectedAppCacheName(bundleName) { continue }
                guard safetyGuard.validateDeletionTarget(stateURL).allowed else { continue }

                let metrics = measureDirectoryOrFile(stateURL)
                guard metrics.bytes >= config.minimumItemBytes else { continue }
                let age = now.timeIntervalSince(metrics.latestModified)
                guard age >= 14 * 24 * 3600 else { continue }

                let runningName = matchingRunningAppName(forCacheName: bundleName, runningApps: runningApps)
                let tier: SafetyTier = runningName == nil ? .safe : .caution
                let reason = runningName == nil
                    ? "Saved window state lama (> 14 hari) — aplikasi tidak aktif."
                    : "\(runningName ?? bundleName) sedang berjalan."

                found.append(
                    JunkItem(
                        id: "savedstate:\(stateURL.path)",
                        name: "Saved State: \(bundleName)",
                        path: stateURL,
                        category: .appCaches,
                        safetyTier: tier,
                        sizeBytes: metrics.bytes,
                        fileCount: metrics.fileCount,
                        reason: reason,
                        runningAppName: runningName
                    )
                )
            }
        }

        return found
    }

    // MARK: - Browser Caches (Caches only — cookies/history/logins untouched)

    private struct BrowserCacheTarget {
        let name: String
        let bundleIDs: [String]
        let relativePaths: [String]
    }

    private func scanBrowserCaches(home: URL, runningApps: [String: String]) -> [JunkItem] {
        let targets: [BrowserCacheTarget] = [
            BrowserCacheTarget(
                name: "Safari Web Cache",
                bundleIDs: ["com.apple.safari"],
                relativePaths: [
                    "Library/Caches/com.apple.Safari",
                    "Library/Containers/com.apple.Safari/Data/Library/Caches/com.apple.Safari"
                ]
            ),
            BrowserCacheTarget(
                name: "Google Chrome Cache",
                bundleIDs: ["com.google.chrome"],
                relativePaths: ["Library/Caches/Google/Chrome"]
            ),
            BrowserCacheTarget(
                name: "Arc Browser Cache",
                bundleIDs: ["company.thebrowser.browser"],
                relativePaths: ["Library/Caches/Arc", "Library/Caches/company.thebrowser.Browser"]
            ),
            BrowserCacheTarget(
                name: "Brave Browser Cache",
                bundleIDs: ["com.brave.browser"],
                relativePaths: ["Library/Caches/BraveSoftware/Brave-Browser"]
            ),
            BrowserCacheTarget(
                name: "Microsoft Edge Cache",
                bundleIDs: ["com.microsoft.edgemac"],
                relativePaths: ["Library/Caches/Microsoft Edge"]
            ),
            BrowserCacheTarget(
                name: "Firefox Cache",
                bundleIDs: ["org.mozilla.firefox"],
                relativePaths: ["Library/Caches/Firefox"]
            )
        ]

        var found: [JunkItem] = []
        for target in targets {
            let activeName = target.bundleIDs.compactMap { runningApps[$0] }.first
            for rel in target.relativePaths {
                let url = home.appendingPathComponent(rel, isDirectory: true)
                guard fileManager.fileExists(atPath: url.path) else { continue }
                guard safetyGuard.validateDeletionTarget(url).allowed else { continue }

                let metrics = measureDirectoryOrFile(url)
                guard metrics.bytes >= config.minimumItemBytes else { continue }

                let tier: SafetyTier = activeName == nil ? .safe : .caution
                let reason = activeName.map { "\($0) sedang aktif — tutup browser agar cache terhapus bersih." }
                    ?? "Hanya cache media/halaman web (cookies, login, bookmark tetap aman)."

                found.append(
                    JunkItem(
                        id: "browser:\(url.path)",
                        name: target.name,
                        path: url,
                        category: .browserCaches,
                        safetyTier: tier,
                        sizeBytes: metrics.bytes,
                        fileCount: metrics.fileCount,
                        reason: reason,
                        runningAppName: activeName
                    )
                )
            }
        }
        return found
    }

    // MARK: - Developer & Build Caches

    private func scanDeveloperJunk(home: URL, runningApps: [String: String]) -> [JunkItem] {
        struct DevTarget {
            let name: String
            let relativePath: String
            let watchBundleIDs: [String]
            let baseTier: SafetyTier
            let safeReason: String
        }

        let xcodeRunning = runningApps["com.apple.dt.xcode"]

        let targets: [DevTarget] = [
            DevTarget(
                name: "Xcode DerivedData",
                relativePath: "Library/Developer/Xcode/DerivedData",
                watchBundleIDs: ["com.apple.dt.xcode"],
                baseTier: .safe,
                safeReason: "Artefak build sementara Xcode (dapat di-rebuild otomatis)."
            ),
            DevTarget(
                name: "CoreSimulator Caches",
                relativePath: "Library/Developer/CoreSimulator/Caches",
                watchBundleIDs: ["com.apple.iphonesimulator", "com.apple.dt.xcode"],
                baseTier: .safe,
                safeReason: "Cache runtime & dyld simulator iOS."
            ),
            DevTarget(
                name: "Xcode iOS DeviceSupport",
                relativePath: "Library/Developer/Xcode/iOS DeviceSupport",
                watchBundleIDs: ["com.apple.dt.xcode"],
                baseTier: .review,
                safeReason: "Simbol debug iOS lama — review versi iOS yang masih dipakai sebelum hapus."
            ),
            DevTarget(
                name: "Homebrew Download Cache",
                relativePath: "Library/Caches/Homebrew",
                watchBundleIDs: [],
                baseTier: .safe,
                safeReason: "Arsip installer .bottle/.tar Homebrew yang sudah terpasang."
            ),
            DevTarget(
                name: "SwiftPM Cache",
                relativePath: "Library/Caches/org.swift.swiftpm",
                watchBundleIDs: ["com.apple.dt.xcode"],
                baseTier: .safe,
                safeReason: "Cache repositori Swift Package Manager."
            ),
            DevTarget(
                name: "Cargo Registry Cache",
                relativePath: ".cargo/registry/cache",
                watchBundleIDs: [],
                baseTier: .safe,
                safeReason: "Arsip crate .crate yang sudah di-cache Cargo."
            ),
            DevTarget(
                name: "npm Cache",
                relativePath: ".npm/_cacache",
                watchBundleIDs: [],
                baseTier: .safe,
                safeReason: "Cache paket npm yang dapat diunduh ulang."
            ),
            DevTarget(
                name: "pip Cache",
                relativePath: ".cache/pip",
                watchBundleIDs: [],
                baseTier: .safe,
                safeReason: "Wheel & download cache Python pip."
            ),
            DevTarget(
                name: "uv Package Cache",
                relativePath: ".cache/uv",
                watchBundleIDs: [],
                baseTier: .safe,
                safeReason: "Cache paket Python uv."
            ),
            DevTarget(
                name: "Yarn Cache",
                relativePath: ".cache/yarn",
                watchBundleIDs: [],
                baseTier: .safe,
                safeReason: "Cache paket Yarn."
            ),
            DevTarget(
                name: "Gradle Cache",
                relativePath: ".gradle/caches",
                watchBundleIDs: [],
                baseTier: .safe,
                safeReason: "Cache build & dependensi Gradle."
            ),
            DevTarget(
                name: "Bun Package Cache",
                relativePath: ".bun/install/cache",
                watchBundleIDs: [],
                baseTier: .safe,
                safeReason: "Cache modul JavaScript/TypeScript Bun."
            ),
            DevTarget(
                name: "Xcode Archives",
                relativePath: "Library/Developer/Xcode/Archives",
                watchBundleIDs: ["com.apple.dt.xcode"],
                baseTier: .review,
                safeReason: "Arsip build Xcode (.xcarchive) — review sebelum hapus agar tidak kehilangan dSYM/build rilis."
            )
        ]

        var found: [JunkItem] = []
        for target in targets {
            let rootURL = home.appendingPathComponent(target.relativePath, isDirectory: true)
            guard fileManager.fileExists(atPath: rootURL.path) else { continue }

            let activeWatchApp = target.watchBundleIDs.compactMap { runningApps[$0] }.first ?? (target.watchBundleIDs.contains("com.apple.dt.xcode") ? xcodeRunning : nil)

            // Scan children of developer roots so individual DerivedData/DeviceSupport items are visible and validated inside allowlist
            if let children = contentsOfDirectory(rootURL), !children.isEmpty {
                for child in children {
                    guard safetyGuard.validateDeletionTarget(child).allowed else { continue }
                    let metrics = measureDirectoryOrFile(child)
                    guard metrics.bytes >= config.minimumItemBytes else { continue }

                    let tier: SafetyTier
                    let reason: String
                    if target.baseTier == .review {
                        tier = .review
                        reason = target.safeReason
                    } else if let activeWatchApp {
                        tier = .caution
                        reason = "\(activeWatchApp) sedang berjalan — tutup dulu agar build aktif tidak terganggu."
                    } else {
                        tier = .safe
                        reason = target.safeReason
                    }

                    found.append(
                        JunkItem(
                            id: "dev:\(child.path)",
                            name: "\(target.name): \(child.lastPathComponent)",
                            path: child,
                            category: .developerJunk,
                            safetyTier: tier,
                            sizeBytes: metrics.bytes,
                            fileCount: metrics.fileCount,
                            reason: reason,
                            runningAppName: activeWatchApp
                        )
                    )
                }
            }
        }
        return found
    }

    // MARK: - Logs & Crash Reports

    private func scanLogsAndCrashReports(home: URL) -> [JunkItem] {
        let logRoots: [(name: String, url: URL)] = [
            ("User App Logs", home.appendingPathComponent("Library/Logs", isDirectory: true)),
            ("Crash Reports", home.appendingPathComponent("Library/Application Support/CrashReporter", isDirectory: true))
        ]

        var found: [JunkItem] = []
        let now = Date()

        for root in logRoots {
            guard let children = contentsOfDirectory(root.url) else { continue }
            for child in children {
                guard safetyGuard.validateDeletionTarget(child).allowed else { continue }
                let metrics = measureDirectoryOrFile(child)
                guard metrics.bytes >= config.minimumItemBytes else { continue }

                let age = now.timeIntervalSince(metrics.latestModified)
                let tier: SafetyTier = age >= config.logAgeThresholdSeconds ? .safe : .caution
                let reason = tier == .safe
                    ? "Log lama (> 3 hari) — aman dihapus untuk hemat ruang."
                    : "Log baru (< 3 hari) — mungkin berguna untuk debugging terbaru."

                found.append(
                    JunkItem(
                        id: "log:\(child.path)",
                        name: "\(root.name): \(child.lastPathComponent)",
                        path: child,
                        category: .logsAndDiagnostics,
                        safetyTier: tier,
                        sizeBytes: metrics.bytes,
                        fileCount: metrics.fileCount,
                        reason: reason
                    )
                )
            }
        }
        return found
    }

    // MARK: - Temporary Files

    private func scanTemporaryFiles() -> [JunkItem] {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        guard let children = contentsOfDirectory(tempDir) else { return [] }

        var totalBytes: UInt64 = 0
        var totalFiles = 0
        let now = Date()
        var staleURLs: [URL] = []

        for child in children {
            guard safetyGuard.validateDeletionTarget(child).allowed else { continue }
            let metrics = measureDirectoryOrFile(child)
            if now.timeIntervalSince(metrics.latestModified) >= 24 * 3600 {
                totalBytes += metrics.bytes
                totalFiles += metrics.fileCount
                staleURLs.append(child)
            }
        }

        // Return individual stale temp entries above floor so every JunkItem maps 1:1 to a validated URL
        var items: [JunkItem] = []
        for url in staleURLs {
            let metrics = measureDirectoryOrFile(url)
            guard metrics.bytes >= config.minimumItemBytes else { continue }
            items.append(
                JunkItem(
                    id: "tmp:\(url.path)",
                    name: "Temp: \(url.lastPathComponent)",
                    path: url,
                    category: .tempFiles,
                    safetyTier: .safe,
                    sizeBytes: metrics.bytes,
                    fileCount: metrics.fileCount,
                    reason: "File temporary user berusia > 24 jam."
                )
            )
        }
        _ = (totalBytes, totalFiles)
        return items
    }

    // MARK: - Trash

    private func scanTrash(home: URL) -> [JunkItem] {
        let trashURL = home.appendingPathComponent(".Trash", isDirectory: true)
        guard let children = contentsOfDirectory(trashURL), !children.isEmpty else { return [] }

        var items: [JunkItem] = []
        for child in children {
            guard safetyGuard.validateDeletionTarget(child).allowed else { continue }
            let metrics = measureDirectoryOrFile(child)
            guard metrics.bytes >= config.minimumItemBytes else { continue }
            items.append(
                JunkItem(
                    id: "trash:\(child.path)",
                    name: "Trash: \(child.lastPathComponent)",
                    path: child,
                    category: .trash,
                    safetyTier: .safe,
                    sizeBytes: metrics.bytes,
                    fileCount: metrics.fileCount,
                    reason: "Item sudah berada di macOS Trash (~/.Trash).",
                    canMoveToTrash: false
                )
            )
        }
        return items
    }

    // MARK: - Large Old Downloads & Stale Installers (Review Only — Never Auto-Cleared)

    private func scanLargeStaleDownloads(home: URL) -> [JunkItem] {
        let reviewFolders: [(label: String, url: URL)] = [
            ("Downloads", home.appendingPathComponent("Downloads", isDirectory: true)),
            ("Desktop", home.appendingPathComponent("Desktop", isDirectory: true)),
            ("Documents", home.appendingPathComponent("Documents", isDirectory: true))
        ]
        let installerExts: Set<String> = ["dmg", "pkg", "iso", "xip"]

        let now = Date()
        var items: [JunkItem] = []
        for folder in reviewFolders {
            guard let children = contentsOfDirectory(folder.url) else { continue }
            for child in children {
                guard safetyGuard.validateDeletionTarget(child).allowed else { continue }
                let metrics = measureDirectoryOrFile(child)
                let ext = child.pathExtension.lowercased()
                let isInstaller = installerExts.contains(ext) && metrics.bytes >= 20 * 1024 * 1024
                let isLargeOld = folder.label == "Downloads"
                    && metrics.bytes >= config.largeDownloadMinimumBytes
                    && now.timeIntervalSince(metrics.latestModified) >= config.largeDownloadAgeSeconds

                guard isLargeOld || (isInstaller && now.timeIntervalSince(metrics.latestModified) >= 14 * 24 * 3600) else {
                    continue
                }

                let reason = isInstaller
                    ? "Installer (.\(ext)) di \(folder.label) tidak disentuh > 14 hari — tinjau manual sebelum hapus."
                    : "File besar (> 100 MB) di \(folder.label) tidak disentuh > 30 hari — tidak pernah dihapus otomatis."

                items.append(
                    JunkItem(
                        id: "download:\(child.path)",
                        name: "\(folder.label): \(child.lastPathComponent)",
                        path: child,
                        category: .largeDownloads,
                        safetyTier: .review,
                        sizeBytes: metrics.bytes,
                        fileCount: metrics.fileCount,
                        reason: reason,
                        isSelected: false
                    )
                )
            }
        }
        return items
    }

    // MARK: - Helpers

    private func contentsOfDirectory(_ url: URL) -> [URL]? {
        try? fileManager.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        )
    }

    private func matchingRunningAppName(forCacheName folderName: String, runningApps: [String: String]) -> String? {
        let lower = folderName.lowercased()
        if let exact = runningApps[lower] {
            return exact
        }
        for (bundleID, appName) in runningApps {
            if lower.contains(bundleID) || (!appName.isEmpty && lower == appName.lowercased()) {
                return appName
            }
        }
        return nil
    }

    private func measureDirectoryOrFile(_ url: URL) -> (bytes: UInt64, fileCount: Int, latestModified: Date) {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]

        guard let rootValues = try? url.resourceValues(forKeys: keys) else {
            return (0, 0, .distantPast)
        }

        // Never follow symlinks when measuring size
        if rootValues.isSymbolicLink == true {
            return (0, 0, rootValues.contentModificationDate ?? .distantPast)
        }

        if rootValues.isRegularFile == true {
            let size = UInt64(rootValues.totalFileAllocatedSize ?? rootValues.fileAllocatedSize ?? rootValues.fileSize ?? 0)
            return (size, 1, rootValues.contentModificationDate ?? .distantPast)
        }

        guard rootValues.isDirectory == true else {
            return (0, 0, rootValues.contentModificationDate ?? .distantPast)
        }

        var totalBytes: UInt64 = 0
        var count = 0
        var latest = rootValues.contentModificationDate ?? .distantPast

        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return (0, 0, latest)
        }

        for case let childURL as URL in enumerator {
            guard let vals = try? childURL.resourceValues(forKeys: keys) else { continue }
            if vals.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if let mod = vals.contentModificationDate, mod > latest {
                latest = mod
            }
            if vals.isRegularFile == true {
                let sz = UInt64(vals.totalFileAllocatedSize ?? vals.fileAllocatedSize ?? vals.fileSize ?? 0)
                totalBytes += sz
                count += 1
            }
        }

        return (totalBytes, max(count, 1), latest)
    }
}
