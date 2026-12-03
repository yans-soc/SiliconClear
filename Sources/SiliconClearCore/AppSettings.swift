import Foundation

public enum AutoCleanSchedule: String, Sendable, Codable, CaseIterable {
    case off
    case hourly
    case every6Hours
    case daily

    public var label: String {
        switch self {
        case .off: return "Mati (Manual)"
        case .hourly: return "Setiap 1 Jam"
        case .every6Hours: return "Setiap 6 Jam"
        case .daily: return "Setiap Hari (24 Jam)"
        }
    }

    public var intervalSeconds: TimeInterval? {
        switch self {
        case .off: return nil
        case .hourly: return 3600
        case .every6Hours: return 6 * 3600
        case .daily: return 24 * 3600
        }
    }
}

public enum AppTheme: String, Sendable, Codable, CaseIterable, Identifiable {
    case cyberNavy
    case royalNeon
    case oceanSun
    case sunsetPlum
    case lavenderCream
    case coralMint
    case aquaViolet
    case sageGold
    case indigoLime
    case mangoMagenta

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .cyberNavy: return "Cyber Navy"
        case .royalNeon: return "Royal Neon"
        case .oceanSun: return "Ocean Sun"
        case .sunsetPlum: return "Sunset Plum"
        case .lavenderCream: return "Lavender Cream"
        case .coralMint: return "Coral Mint"
        case .aquaViolet: return "Aqua Violet"
        case .sageGold: return "Sage Gold"
        case .indigoLime: return "Indigo Lime"
        case .mangoMagenta: return "Mango Magenta"
        }
    }

    public var primaryHex: String {
        switch self {
        case .cyberNavy: return "#04044A"
        case .royalNeon: return "#000675"
        case .oceanSun: return "#007CBE"
        case .sunsetPlum: return "#E57A44"
        case .lavenderCream: return "#F1FEC6"
        case .coralMint: return "#DB5375"
        case .aquaViolet: return "#02C3BD"
        case .sageGold: return "#629460"
        case .indigoLime: return "#414288"
        case .mangoMagenta: return "#FFC145"
        }
    }

    public var secondaryHex: String {
        switch self {
        case .cyberNavy: return "#00A4FF"
        case .royalNeon: return "#00E7FF"
        case .oceanSun: return "#FFF7AE"
        case .sunsetPlum: return "#251351"
        case .lavenderCream: return "#A882DD"
        case .coralMint: return "#B3FFB3"
        case .aquaViolet: return "#4E148C"
        case .sageGold: return "#F4D35E"
        case .indigoLime: return "#B0DB43"
        case .mangoMagenta: return "#EC368D"
        }
    }

    public var accentHex: String {
        switch self {
        case .cyberNavy: return "#00E7FF"
        case .royalNeon: return "#00A4FF"
        case .oceanSun: return "#007CBE"
        case .sunsetPlum: return "#E57A44"
        case .lavenderCream: return "#A882DD"
        case .coralMint: return "#DB5375"
        case .aquaViolet: return "#02C3BD"
        case .sageGold: return "#F4D35E"
        case .indigoLime: return "#B0DB43"
        case .mangoMagenta: return "#EC368D"
        }
    }
}

public enum OverlayDisplayMode: String, Sendable, Codable, CaseIterable, Identifiable {
    case whenMinimized
    case always
    case off

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .whenMinimized: return "Saat Aplikasi Diminimize / Ditutup"
        case .always: return "Selalu Tampilkan di Layar"
        case .off: return "Nonaktif (Manual Saja)"
        }
    }

    public var description: String {
        switch self {
        case .whenMinimized: return "Overlay otomatis muncul ketika jendela Dashboard diminimize atau ditutup."
        case .always: return "Overlay selalu mengambang di layar meskipun Dashboard sedang terbuka."
        case .off: return "Overlay tidak muncul otomatis; hanya tampil jika dibuka manual dari Menu Bar."
        }
    }
}

public enum AppAppearanceMode: String, Sendable, Codable, CaseIterable, Identifiable {
    case dark
    case light

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .dark: return "Dark Mode"
        case .light: return "Light Mode"
        }
    }

    public var systemImage: String {
        switch self {
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        }
    }
}

public enum OverlayCorner: String, Sendable, Codable, CaseIterable {
    case topRight
    case topLeft
    case bottomRight
    case bottomLeft

    public var label: String {
        switch self {
        case .topRight: return "Kanan Atas"
        case .topLeft: return "Kiri Atas"
        case .bottomRight: return "Kanan Bawah"
        case .bottomLeft: return "Kiri Bawah"
        }
    }
}

public struct AppPreferences: Sendable, Codable, Equatable {
    public var autoScanOnLaunch: Bool
    public var autoCleanSafeJunk: Bool
    public var schedule: AutoCleanSchedule
    public var autoPurgeOnCriticalPressure: Bool
    public var autoPurgeCooldownMinutes: Int
    public var safeJunkThresholdGB: Double
    public var moveToTrashInsteadOfDelete: Bool
    public var showMemoryInMenuBar: Bool
    public var enableNotifications: Bool

    // Overlay, Appearance & Theme settings
    public var appearanceMode: AppAppearanceMode
    public var overlayDisplayMode: OverlayDisplayMode
    public var overlayCorner: OverlayCorner
    public var overlayCustomX: Double?
    public var overlayCustomY: Double?
    public var isOverlayPinned: Bool
    public var selectedTheme: AppTheme

    // Feature / Scan category toggles
    public var scanAppCaches: Bool
    public var scanBrowserCaches: Bool
    public var scanDeveloperJunk: Bool
    public var scanLogsAndDiagnostics: Bool
    public var scanTempFiles: Bool
    public var scanTrash: Bool
    public var scanLargeDownloads: Bool

    public init(
        autoScanOnLaunch: Bool,
        autoCleanSafeJunk: Bool,
        schedule: AutoCleanSchedule,
        autoPurgeOnCriticalPressure: Bool,
        autoPurgeCooldownMinutes: Int,
        safeJunkThresholdGB: Double,
        moveToTrashInsteadOfDelete: Bool,
        showMemoryInMenuBar: Bool,
        enableNotifications: Bool,
        appearanceMode: AppAppearanceMode = .dark,
        overlayDisplayMode: OverlayDisplayMode,
        overlayCorner: OverlayCorner,
        overlayCustomX: Double?,
        overlayCustomY: Double?,
        isOverlayPinned: Bool,
        selectedTheme: AppTheme,
        scanAppCaches: Bool,
        scanBrowserCaches: Bool,
        scanDeveloperJunk: Bool,
        scanLogsAndDiagnostics: Bool,
        scanTempFiles: Bool,
        scanTrash: Bool,
        scanLargeDownloads: Bool
    ) {
        self.autoScanOnLaunch = autoScanOnLaunch
        self.autoCleanSafeJunk = autoCleanSafeJunk
        self.schedule = schedule
        self.autoPurgeOnCriticalPressure = autoPurgeOnCriticalPressure
        self.autoPurgeCooldownMinutes = autoPurgeCooldownMinutes
        self.safeJunkThresholdGB = safeJunkThresholdGB
        self.moveToTrashInsteadOfDelete = moveToTrashInsteadOfDelete
        self.showMemoryInMenuBar = showMemoryInMenuBar
        self.enableNotifications = enableNotifications
        self.appearanceMode = appearanceMode
        self.overlayDisplayMode = overlayDisplayMode
        self.overlayCorner = overlayCorner
        self.overlayCustomX = overlayCustomX
        self.overlayCustomY = overlayCustomY
        self.isOverlayPinned = isOverlayPinned
        self.selectedTheme = selectedTheme
        self.scanAppCaches = scanAppCaches
        self.scanBrowserCaches = scanBrowserCaches
        self.scanDeveloperJunk = scanDeveloperJunk
        self.scanLogsAndDiagnostics = scanLogsAndDiagnostics
        self.scanTempFiles = scanTempFiles
        self.scanTrash = scanTrash
        self.scanLargeDownloads = scanLargeDownloads
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppPreferences.default
        autoScanOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .autoScanOnLaunch) ?? d.autoScanOnLaunch
        autoCleanSafeJunk = try c.decodeIfPresent(Bool.self, forKey: .autoCleanSafeJunk) ?? d.autoCleanSafeJunk
        schedule = try c.decodeIfPresent(AutoCleanSchedule.self, forKey: .schedule) ?? d.schedule
        autoPurgeOnCriticalPressure = try c.decodeIfPresent(Bool.self, forKey: .autoPurgeOnCriticalPressure) ?? d.autoPurgeOnCriticalPressure
        autoPurgeCooldownMinutes = try c.decodeIfPresent(Int.self, forKey: .autoPurgeCooldownMinutes) ?? d.autoPurgeCooldownMinutes
        safeJunkThresholdGB = try c.decodeIfPresent(Double.self, forKey: .safeJunkThresholdGB) ?? d.safeJunkThresholdGB
        moveToTrashInsteadOfDelete = try c.decodeIfPresent(Bool.self, forKey: .moveToTrashInsteadOfDelete) ?? d.moveToTrashInsteadOfDelete
        showMemoryInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showMemoryInMenuBar) ?? d.showMemoryInMenuBar
        enableNotifications = try c.decodeIfPresent(Bool.self, forKey: .enableNotifications) ?? d.enableNotifications
        appearanceMode = try c.decodeIfPresent(AppAppearanceMode.self, forKey: .appearanceMode) ?? .dark
        overlayDisplayMode = try c.decodeIfPresent(OverlayDisplayMode.self, forKey: .overlayDisplayMode) ?? d.overlayDisplayMode
        overlayCorner = try c.decodeIfPresent(OverlayCorner.self, forKey: .overlayCorner) ?? d.overlayCorner
        overlayCustomX = try c.decodeIfPresent(Double.self, forKey: .overlayCustomX)
        overlayCustomY = try c.decodeIfPresent(Double.self, forKey: .overlayCustomY)
        isOverlayPinned = try c.decodeIfPresent(Bool.self, forKey: .isOverlayPinned) ?? d.isOverlayPinned
        selectedTheme = try c.decodeIfPresent(AppTheme.self, forKey: .selectedTheme) ?? d.selectedTheme
        scanAppCaches = try c.decodeIfPresent(Bool.self, forKey: .scanAppCaches) ?? d.scanAppCaches
        scanBrowserCaches = try c.decodeIfPresent(Bool.self, forKey: .scanBrowserCaches) ?? d.scanBrowserCaches
        scanDeveloperJunk = try c.decodeIfPresent(Bool.self, forKey: .scanDeveloperJunk) ?? d.scanDeveloperJunk
        scanLogsAndDiagnostics = try c.decodeIfPresent(Bool.self, forKey: .scanLogsAndDiagnostics) ?? d.scanLogsAndDiagnostics
        scanTempFiles = try c.decodeIfPresent(Bool.self, forKey: .scanTempFiles) ?? d.scanTempFiles
        scanTrash = try c.decodeIfPresent(Bool.self, forKey: .scanTrash) ?? d.scanTrash
        scanLargeDownloads = try c.decodeIfPresent(Bool.self, forKey: .scanLargeDownloads) ?? d.scanLargeDownloads
    }

    public static let `default` = AppPreferences(
        autoScanOnLaunch: true,
        autoCleanSafeJunk: false,
        schedule: .every6Hours,
        autoPurgeOnCriticalPressure: false,
        autoPurgeCooldownMinutes: 20,
        safeJunkThresholdGB: 1.5,
        moveToTrashInsteadOfDelete: false,
        showMemoryInMenuBar: true,
        enableNotifications: true,
        appearanceMode: .dark,
        overlayDisplayMode: .whenMinimized,
        overlayCorner: .topRight,
        overlayCustomX: nil,
        overlayCustomY: nil,
        isOverlayPinned: false,
        selectedTheme: .cyberNavy,
        scanAppCaches: true,
        scanBrowserCaches: true,
        scanDeveloperJunk: true,
        scanLogsAndDiagnostics: true,
        scanTempFiles: true,
        scanTrash: true,
        scanLargeDownloads: true
    )
}

public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefsKey = "com.siliconclear.preferences.v2"
    private let historyKey = "com.siliconclear.activityHistory.v1"
    private let maxHistoryEntries = 50

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadPreferences() -> AppPreferences {
        guard let data = defaults.data(forKey: prefsKey),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return .default
        }
        return decoded
    }

    public func savePreferences(_ prefs: AppPreferences) {
        if let data = try? JSONEncoder().encode(prefs) {
            defaults.set(data, forKey: prefsKey)
        }
    }

    public func loadHistory() -> [ActivityEntry] {
        guard let data = defaults.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([ActivityEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    public func appendHistory(_ entry: ActivityEntry) {
        var current = loadHistory()
        current.insert(entry, at: 0)
        if current.count > maxHistoryEntries {
            current = Array(current.prefix(maxHistoryEntries))
        }
        if let data = try? JSONEncoder().encode(current) {
            defaults.set(data, forKey: historyKey)
        }
    }

    public func clearHistory() {
        defaults.removeObject(forKey: historyKey)
    }
}
