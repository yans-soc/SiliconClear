import Darwin
import Foundation

public struct LaunchAgentStatus: Sendable, Equatable {
    public let isInstalled: Bool
    public let plistURL: URL
    public let executablePath: String?
}

/// Manages a user-level macOS LaunchAgent (`~/Library/LaunchAgents/com.siliconclear.app.plist`)
/// so SiliconClear starts automatically at login without requiring paid notarization.
public final class LaunchAgentManager: @unchecked Sendable {
    public static let label = "com.siliconclear.app"
    private let fileManager: FileManager
    private let launchAgentsDir: URL

    public init(fileManager: FileManager = .default, launchAgentsDir: URL? = nil) {
        self.fileManager = fileManager
        self.launchAgentsDir = launchAgentsDir ?? fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }

    public var plistURL: URL {
        launchAgentsDir.appendingPathComponent("\(Self.label).plist")
    }

    public func status() -> LaunchAgentStatus {
        let exists = fileManager.fileExists(atPath: plistURL.path)
        var execPath: String?
        if exists,
           let data = try? Data(contentsOf: plistURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let args = plist["ProgramArguments"] as? [String] {
            execPath = args.first
        }
        return LaunchAgentStatus(isInstalled: exists, plistURL: plistURL, executablePath: execPath)
    }

    public func install(executablePath: String) throws {
        guard executablePath.hasPrefix("/") else {
            throw NSError(domain: "com.siliconclear.launchagent", code: 1, userInfo: [NSLocalizedDescriptionKey: "Executable path must be absolute."])
        }
        var execStat = stat()
        guard lstat(executablePath, &execStat) == 0,
              (execStat.st_mode & S_IFMT) == S_IFREG,
              access(executablePath, X_OK) == 0 else {
            throw NSError(domain: "com.siliconclear.launchagent", code: 2, userInfo: [NSLocalizedDescriptionKey: "Executable path must be an existing, non-symlink executable file."])
        }

        try fileManager.createDirectory(at: launchAgentsDir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]

        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: plistURL.path)
        let domainTarget = "gui/\(getuid())"
        _ = runLaunchctl(["bootout", domainTarget, plistURL.path])
        if runLaunchctl(["bootstrap", domainTarget, plistURL.path]) != 0 {
            _ = runLaunchctl(["load", "-w", plistURL.path])
        }
    }

    public func uninstall() throws {
        if fileManager.fileExists(atPath: plistURL.path) {
            let domainTarget = "gui/\(getuid())"
            if runLaunchctl(["bootout", domainTarget, plistURL.path]) != 0 {
                _ = runLaunchctl(["unload", "-w", plistURL.path])
            }
            try fileManager.removeItem(at: plistURL)
        }
    }

    private func runLaunchctl(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            return -1
        }
    }
}
