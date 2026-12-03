import AppKit
import Darwin
import Foundation

public struct SafetyDecision: Sendable, Equatable {
    public let allowed: Bool
    public let reason: String

    public init(allowed: Bool, reason: String) {
        self.allowed = allowed
        self.reason = reason
    }
}

/// Enforces strict canonical path boundaries and macOS protection rules
/// so no cleaner action can touch system files, credentials, or symlink targets outside allowlisted roots.
public struct SafetyGuard: Sendable {
    public let homeDirectory: URL
    public let allowedRoots: [URL]
    public let protectedBundlePrefixes: [String]
    public let protectedPathComponents: [String]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        temporaryDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
        additionalAllowedRoots: [URL] = []
    ) {
        let canonicalHome = homeDirectory.resolvingSymlinksInPath().standardizedFileURL
        self.homeDirectory = canonicalHome

        let defaultRoots: [URL] = [
            canonicalHome.appendingPathComponent("Library/Caches", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Logs", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Saved Application State", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Developer/Xcode/Archives", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Developer/CoreSimulator/Caches", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Containers", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Group Containers", isDirectory: true),
            canonicalHome.appendingPathComponent("Library/Application Support/CrashReporter", isDirectory: true),
            canonicalHome.appendingPathComponent(".Trash", isDirectory: true),
            canonicalHome.appendingPathComponent(".cargo/registry/cache", isDirectory: true),
            canonicalHome.appendingPathComponent(".npm/_cacache", isDirectory: true),
            canonicalHome.appendingPathComponent(".gradle/caches", isDirectory: true),
            canonicalHome.appendingPathComponent(".bun/install/cache", isDirectory: true),
            canonicalHome.appendingPathComponent(".cache/pip", isDirectory: true),
            canonicalHome.appendingPathComponent(".cache/uv", isDirectory: true),
            canonicalHome.appendingPathComponent(".cache/yarn", isDirectory: true),
            canonicalHome.appendingPathComponent(".cache/typescript", isDirectory: true),
            canonicalHome.appendingPathComponent("Downloads", isDirectory: true),
            temporaryDirectory
        ]

        self.allowedRoots = (defaultRoots + additionalAllowedRoots)
            .map { $0.resolvingSymlinksInPath().standardizedFileURL }

        self.protectedBundlePrefixes = [
            "com.apple.icloud",
            "com.apple.cloudd",
            "com.apple.bird",
            "com.apple.accountsd",
            "com.apple.security",
            "com.apple.keychain",
            "com.apple.finder",
            "com.apple.spotlight",
            "com.apple.photolibraryd",
            "com.apple.Mail",
            "com.apple.MobileSMS",
            "com.apple.Notes",
            "com.apple.homed",
            "com.apple.TCC",
            "com.siliconclear",
            "SiriTTS",
            "GeoServices",
            "CloudKit",
            "PassKit",
            "familycircled",
            "Animoji"
        ]

        self.protectedPathComponents = [
            "Keychains",
            ".ssh",
            ".gnupg",
            "Cookies",
            "Local Storage",
            "IndexedDB",
            "Bookmarks",
            "Login Data",
            "Preferences",
            "Application Support/AddressBook",
            "Application Support/MobileSync"
        ]
    }

    public func validateDeletionTarget(_ url: URL) -> SafetyDecision {
        let canonicalPath = url.resolvingSymlinksInPath().standardizedFileURL.path

        if canonicalPath == "/" || canonicalPath == homeDirectory.path {
            return SafetyDecision(allowed: false, reason: "Root or home directory is strictly protected.")
        }

        if canonicalPath.hasPrefix("/System") || canonicalPath.hasPrefix("/usr") || canonicalPath.hasPrefix("/bin") || canonicalPath.hasPrefix("/sbin") || canonicalPath.hasPrefix("/Library/Apple") {
            return SafetyDecision(allowed: false, reason: "macOS system directory is protected.")
        }

        for protectedSegment in protectedPathComponents {
            if canonicalPath.localizedCaseInsensitiveContains(protectedSegment) {
                return SafetyDecision(allowed: false, reason: "Protected path segment: \(protectedSegment)")
            }
        }

        let fileName = URL(fileURLWithPath: canonicalPath).lastPathComponent
        for prefix in protectedBundlePrefixes {
            if fileName.lowercased().hasPrefix(prefix.lowercased()) {
                return SafetyDecision(allowed: false, reason: "Protected Apple/system bundle cache: \(fileName)")
            }
        }

        // Reject symlinks directly & fail-closed on lstat errors like ELOOP (prevents TOCTOU symlink-swap attacks)
        var linkStat = stat()
        if lstat(url.path, &linkStat) == 0 {
            if (linkStat.st_mode & S_IFMT) == S_IFLNK {
                return SafetyDecision(allowed: false, reason: "Symbolic links are never deleted directly.")
            }
            if linkStat.st_uid != getuid() {
                return SafetyDecision(allowed: false, reason: "Target is not owned by the current user.")
            }
        } else if errno != ENOENT {
            return SafetyDecision(allowed: false, reason: "Unable to safely inspect target metadata (errno \(errno)).")
        }

        let matchingRoot = allowedRoots.first { root in
            let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
            return canonicalPath.hasPrefix(rootPath) && canonicalPath != root.path
        }

        guard let matchingRoot else {
            return SafetyDecision(allowed: false, reason: "Path is outside allowlisted cache/junk directories.")
        }

        // Reject symbolic links in any intermediate ancestor directory between matchingRoot and url
        var cursor = url.deletingLastPathComponent()
        var depthGuard = 0
        while depthGuard < 64 {
            let cursorCanonical = cursor.resolvingSymlinksInPath().standardizedFileURL.path
            if cursorCanonical == matchingRoot.path || cursorCanonical == "/" {
                break
            }
            var ancestorStat = stat()
            if lstat(cursor.path, &ancestorStat) == 0, (ancestorStat.st_mode & S_IFMT) == S_IFLNK {
                return SafetyDecision(allowed: false, reason: "Intermediate ancestor directory is a symbolic link.")
            }
            let next = cursor.deletingLastPathComponent()
            if next.path == cursor.path { break }
            cursor = next
            depthGuard += 1
        }

        // Verify parent directory is not world-writable without sticky bit
        let parentPath = url.deletingLastPathComponent().path
        var parentStat = stat()
        if lstat(parentPath, &parentStat) == 0 {
            let isWorldWritable = (parentStat.st_mode & S_IWOTH) != 0
            let hasStickyBit = (parentStat.st_mode & S_ISVTX) != 0
            if isWorldWritable && !hasStickyBit {
                return SafetyDecision(allowed: false, reason: "Parent directory is world-writable without sticky bit.")
            }
        }

        // Verify target resides on the same filesystem device as its allowlisted root (blocks mount points)
        var rootStat = stat()
        if lstat(url.path, &linkStat) == 0, stat(matchingRoot.path, &rootStat) == 0 {
            if linkStat.st_dev != rootStat.st_dev {
                return SafetyDecision(allowed: false, reason: "Target crosses a filesystem mount boundary.")
            }
        }

        // Reject if the target itself is an allowlisted top-level container like ~/Library/Containers or ~/Library/Group Containers,
        // or a Container root itself (only .../Data/Library/Caches inside third-party/Safari Containers is allowed)
        let containersRoot = homeDirectory.appendingPathComponent("Library/Containers").path
        let groupContainersRoot = homeDirectory.appendingPathComponent("Library/Group Containers").path
        if canonicalPath == containersRoot || canonicalPath == groupContainersRoot {
            return SafetyDecision(allowed: false, reason: "Containers root cannot be deleted directly.")
        }
        if canonicalPath.hasPrefix(containersRoot + "/") && !canonicalPath.contains("/Data/Library/Caches") {
            return SafetyDecision(allowed: false, reason: "Only cache folders inside Containers (/Data/Library/Caches) are allowed.")
        }
        if canonicalPath.hasPrefix(groupContainersRoot + "/") && !canonicalPath.contains("/Library/Caches") {
            return SafetyDecision(allowed: false, reason: "Only cache folders inside Group Containers (/Library/Caches) are allowed.")
        }

        return SafetyDecision(allowed: true, reason: "Within verified cache/junk allowlist.")
    }

    /// Validates user-initiated permanent deletion of a Large File entry:
    /// must be a user-owned regular file inside `homeDirectory` with zero symlinks in the leaf or any ancestor,
    /// and never inside `/Library/`, `.ssh`, `.gnupg`, `Keychains`, `Applications`, `.Trash`, or cloud/photo libraries.
    public func validateLargeFileDeletion(_ url: URL) -> SafetyDecision {
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL.path
        let homePrefix = homeDirectory.path.hasSuffix("/") ? homeDirectory.path : homeDirectory.path + "/"
        guard canonical.hasPrefix(homePrefix) else {
            return SafetyDecision(allowed: false, reason: "File berada di luar direktori home pengguna.")
        }

        let forbiddenFragments = [
            "/Library/", "/.ssh/", "/.gnupg/", "/Keychains/", "/Cookies/",
            "/Preferences/", "/Applications/", "/.Trash/",
            "Mobile Documents", "CloudStorage", ".photoslibrary"
        ]
        if let hit = forbiddenFragments.first(where: { canonical.localizedCaseInsensitiveContains($0) }) {
            return SafetyDecision(allowed: false, reason: "Direktori sistem, cloud, atau kredensial dilindungi (\(hit)).")
        }

        var st = stat()
        guard lstat(url.path, &st) == 0 else {
            return SafetyDecision(allowed: false, reason: "File tidak ditemukan atau tidak dapat diakses.")
        }
        if (st.st_mode & S_IFMT) == S_IFLNK {
            return SafetyDecision(allowed: false, reason: "Symbolic link tidak dapat dihapus permanen.")
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return SafetyDecision(allowed: false, reason: "Hanya file reguler yang dapat dihapus dari Large Files.")
        }
        if st.st_uid != getuid() {
            return SafetyDecision(allowed: false, reason: "File bukan milik pengguna saat ini.")
        }

        // Reject symbolic links in any intermediate ancestor directory between homeDirectory and url
        var cursor = url.deletingLastPathComponent()
        var depthGuard = 0
        while depthGuard < 64 {
            let cursorCanonical = cursor.resolvingSymlinksInPath().standardizedFileURL.path
            if cursorCanonical == homeDirectory.path || cursorCanonical == "/" {
                break
            }
            var ancestorStat = stat()
            if lstat(cursor.path, &ancestorStat) == 0, (ancestorStat.st_mode & S_IFMT) == S_IFLNK {
                return SafetyDecision(allowed: false, reason: "Direktori induk mengandung symbolic link.")
            }
            let next = cursor.deletingLastPathComponent()
            if next.path == cursor.path { break }
            cursor = next
            depthGuard += 1
        }

        return SafetyDecision(allowed: true, reason: "Regular user-owned file verified for permanent deletion.")
    }

    public func isProtectedAppCacheName(_ folderName: String) -> Bool {
        let lower = folderName.lowercased()
        if protectedBundlePrefixes.contains(where: { lower.hasPrefix($0.lowercased()) }) {
            return true
        }
        // Protect core Apple daemon caches while still allowing Safari/Xcode/third-party caches
        if lower.hasPrefix("com.apple.") && !["com.apple.safari", "com.apple.dt.xcode", "com.apple.helpd"].contains(lower) {
            return true
        }
        return false
    }

    public func runningApplicationNamesByBundleID() -> [String: String] {
        var map: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let bundleID = app.bundleIdentifier?.lowercased() {
                map[bundleID] = app.localizedName ?? bundleID
            }
        }
        return map
    }
}
