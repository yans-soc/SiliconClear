import AppKit
import Darwin
import Foundation

public struct InstallStatus: Sendable, Equatable {
    public let isInstalled: Bool
    public let destinationURL: URL
    public let installedVersion: String?
    public let isRunningFromDestination: Bool

    public init(
        isInstalled: Bool,
        destinationURL: URL,
        installedVersion: String?,
        isRunningFromDestination: Bool
    ) {
        self.isInstalled = isInstalled
        self.destinationURL = destinationURL
        self.installedVersion = installedVersion
        self.isRunningFromDestination = isRunningFromDestination
    }
}

public enum InstallError: LocalizedError, Equatable {
    case alreadyInstalled(path: String, version: String?)
    case sourceNotAppBundle(path: String)
    case nothingToUninstall(path: String)
    case unsafeUninstallTarget(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case let .alreadyInstalled(path, version):
            let ver = version.map { " (v\($0))" } ?? ""
            return "SiliconClear\(ver) sudah terinstall di \(path). Hapus versi sebelumnya terlebih dahulu sebelum reinstall."
        case let .sourceNotAppBundle(path):
            return "Sumber bukan bundle .app yang valid: \(path)"
        case let .nothingToUninstall(path):
            return "Tidak ada instalasi SiliconClear di \(path)."
        case let .unsafeUninstallTarget(path, reason):
            return "Target uninstall ditolak (\(path)): \(reason)"
        }
    }
}

public struct UninstallResult: Sendable, Equatable {
    public let removedPath: String
    public let removedLaunchAgent: Bool
    public let shouldTerminateCurrentApp: Bool

    public init(removedPath: String, removedLaunchAgent: Bool, shouldTerminateCurrentApp: Bool) {
        self.removedPath = removedPath
        self.removedLaunchAgent = removedLaunchAgent
        self.shouldTerminateCurrentApp = shouldTerminateCurrentApp
    }
}

public final class InstallManager: @unchecked Sendable {
    private let fileManager: FileManager
    public let defaultDestinationURL: URL

    public init(
        fileManager: FileManager = .default,
        defaultDestinationURL: URL = URL(fileURLWithPath: "/Applications/SiliconClear.app", isDirectory: true)
    ) {
        self.fileManager = fileManager
        self.defaultDestinationURL = defaultDestinationURL
    }

    public func currentStatus(currentBundleURL: URL = Bundle.main.bundleURL) -> InstallStatus {
        let dest = defaultDestinationURL
        let exists = fileManager.fileExists(atPath: dest.path)
        let version = exists ? readBundleVersion(at: dest) : nil
        let isSame = currentBundleURL.resolvingSymlinksInPath().standardizedFileURL == dest.resolvingSymlinksInPath().standardizedFileURL
        return InstallStatus(
            isInstalled: exists,
            destinationURL: dest,
            installedVersion: version,
            isRunningFromDestination: isSame
        )
    }

    public func install(
        from sourceBundleURL: URL,
        to destinationURL: URL? = nil,
        removeExistingFirst: Bool
    ) throws {
        let dest = destinationURL ?? defaultDestinationURL
        var srcStat = stat()
        guard sourceBundleURL.pathExtension == "app",
              lstat(sourceBundleURL.path, &srcStat) == 0,
              (srcStat.st_mode & S_IFMT) == S_IFDIR else {
            throw InstallError.sourceNotAppBundle(path: sourceBundleURL.path)
        }

        if fileManager.fileExists(atPath: dest.path) {
            guard removeExistingFirst else {
                throw InstallError.alreadyInstalled(path: dest.path, version: readBundleVersion(at: dest))
            }
            // Validate destination before removing previous installation (never remove symlinks or foreign bundles)
            try validateUninstallTarget(dest)
            try fileManager.removeItem(at: dest)
        }

        let parentDir = dest.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parentDir.path) {
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        try fileManager.copyItem(at: sourceBundleURL, to: dest)
    }

    @discardableResult
    public func uninstall(
        at destinationURL: URL? = nil,
        currentBundleURL: URL = Bundle.main.bundleURL,
        launchAgentManager: LaunchAgentManager = LaunchAgentManager(),
        allowAdminPrompt: Bool = true
    ) throws -> UninstallResult {
        let dest = destinationURL ?? defaultDestinationURL
        guard fileManager.fileExists(atPath: dest.path) else {
            throw InstallError.nothingToUninstall(path: dest.path)
        }
        try validateUninstallTarget(dest)

        // 1. Cleanly unload & remove LaunchAgent if installed
        var removedAgent = false
        if launchAgentManager.status().isInstalled {
            try? launchAgentManager.uninstall()
            removedAgent = !launchAgentManager.status().isInstalled
        }

        // 2. Terminate any other running instances from that bundle (excluding self)
        let currentPID = ProcessInfo.processInfo.processIdentifier
        if let bundleID = Bundle.main.bundleIdentifier {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where app.processIdentifier != currentPID {
                app.terminate()
            }
        }

        let isRunningFromDest = currentBundleURL.resolvingSymlinksInPath().standardizedFileURL
            == dest.resolvingSymlinksInPath().standardizedFileURL

        // 3. Remove the .app bundle (fallback to macOS Admin prompt with safe positional argv — zero shell interpolation)
        do {
            try fileManager.removeItem(at: dest)
        } catch {
            guard allowAdminPrompt else { throw error }
            let script = """
            on run argv
                do shell script "/bin/rm -rf -- " & quoted form of (item 1 of argv) with administrator privileges
            end run
            """
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script, "--", dest.path]
            proc.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            let errPipe = Pipe()
            proc.standardOutput = Pipe()
            proc.standardError = errPipe
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus != 0 {
                let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw NSError(
                    domain: "com.siliconclear.install",
                    code: Int(proc.terminationStatus),
                    userInfo: [NSLocalizedDescriptionKey: errText.isEmpty ? "Gagal menghapus \(dest.path)." : errText]
                )
            }
        }

        return UninstallResult(
            removedPath: dest.path,
            removedLaunchAgent: removedAgent,
            shouldTerminateCurrentApp: isRunningFromDest
        )
    }

    public func readBundleVersion(at bundleURL: URL) -> String? {
        let plistURL = bundleURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return dict["CFBundleShortVersionString"] as? String
    }

    /// Strict guardrail before uninstalling (especially before privileged admin removal):
    /// rejects symlinks, non-`.app` paths, root/Applications itself, and non-SiliconClear bundles.
    public func validateUninstallTarget(_ dest: URL) throws {
        guard dest.pathExtension == "app" else {
            throw InstallError.unsafeUninstallTarget(path: dest.path, reason: "Target bukan bundle .app.")
        }
        var st = stat()
        guard lstat(dest.path, &st) == 0 else {
            throw InstallError.nothingToUninstall(path: dest.path)
        }
        if (st.st_mode & S_IFMT) == S_IFLNK {
            throw InstallError.unsafeUninstallTarget(path: dest.path, reason: "Symbolic link tidak diizinkan untuk uninstall.")
        }
        guard (st.st_mode & S_IFMT) == S_IFDIR else {
            throw InstallError.unsafeUninstallTarget(path: dest.path, reason: "Target bukan direktori bundle .app.")
        }
        let canonical = dest.resolvingSymlinksInPath().standardizedFileURL.path
        if canonical == "/" || canonical == "/Applications" || canonical.hasPrefix("/System/") {
            throw InstallError.unsafeUninstallTarget(path: dest.path, reason: "Direktori sistem dilindungi.")
        }
        let plistURL = dest.appendingPathComponent("Contents/Info.plist")
        if let data = try? Data(contentsOf: plistURL),
           let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let bundleID = dict["CFBundleIdentifier"] as? String,
           bundleID != "com.siliconclear.app" {
            throw InstallError.unsafeUninstallTarget(path: dest.path, reason: "Bundle identifier bukan com.siliconclear.app (\(bundleID)).")
        }
    }
}
