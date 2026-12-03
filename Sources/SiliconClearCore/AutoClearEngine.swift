import Foundation

public struct AutoClearEvaluation: Sendable, Equatable {
    public let shouldCleanSafeJunk: Bool
    public let reason: String

    public init(shouldCleanSafeJunk: Bool, reason: String) {
        self.shouldCleanSafeJunk = shouldCleanSafeJunk
        self.reason = reason
    }
}

public final class AutoClearEngine: @unchecked Sendable {
    public let scanner: JunkScanner
    public let cleaner: JunkCleaner
    public let memoryMonitor: MemoryMonitor
    public let notifications: NotificationService

    public init(
        scanner: JunkScanner = JunkScanner(),
        cleaner: JunkCleaner = JunkCleaner(),
        memoryMonitor: MemoryMonitor = MemoryMonitor(),
        notifications: NotificationService = NotificationService()
    ) {
        self.scanner = scanner
        self.cleaner = cleaner
        self.memoryMonitor = memoryMonitor
        self.notifications = notifications
    }

    public func evaluateScheduledAutoClean(
        report: ScanReport,
        preferences: AppPreferences,
        lastAutoCleanAt: Date?,
        now: Date = Date()
    ) -> AutoClearEvaluation {
        guard preferences.autoCleanSafeJunk else {
            return AutoClearEvaluation(shouldCleanSafeJunk: false, reason: "Auto-clean safe junk is disabled.")
        }

        let safeBytes = report.safeReclaimableBytes
        guard safeBytes > 0 else {
            return AutoClearEvaluation(shouldCleanSafeJunk: false, reason: "No auto-clear eligible safe junk found.")
        }

        let thresholdBytes = UInt64(max(0.1, preferences.safeJunkThresholdGB) * 1_073_741_824.0)
        if safeBytes >= thresholdBytes {
            return AutoClearEvaluation(
                shouldCleanSafeJunk: true,
                reason: "Safe junk (\(ByteFormatting.string(safeBytes))) exceeded threshold (\(ByteFormatting.string(thresholdBytes)))."
            )
        }

        if let interval = preferences.schedule.intervalSeconds {
            if let lastAutoCleanAt {
                let elapsed = now.timeIntervalSince(lastAutoCleanAt)
                if elapsed >= interval {
                    return AutoClearEvaluation(
                        shouldCleanSafeJunk: true,
                        reason: "Scheduled interval (\(preferences.schedule.label)) elapsed."
                    )
                }
            } else {
                return AutoClearEvaluation(
                    shouldCleanSafeJunk: true,
                    reason: "Initial scheduled run (\(preferences.schedule.label))."
                )
            }
        }

        return AutoClearEvaluation(shouldCleanSafeJunk: false, reason: "Below size threshold and schedule not due yet.")
    }

    public func shouldTriggerAutoPurge(
        pressure: MemoryPressureLevel,
        preferences: AppPreferences,
        lastAutoPurgeAt: Date?,
        now: Date = Date()
    ) -> Bool {
        guard preferences.autoPurgeOnCriticalPressure else { return false }
        guard pressure == .critical else { return false }

        if let lastAutoPurgeAt {
            let cooldown = TimeInterval(max(5, preferences.autoPurgeCooldownMinutes) * 60)
            if now.timeIntervalSince(lastAutoPurgeAt) < cooldown {
                return false
            }
        }
        return true
    }

    public func runSafeAutoClean(
        report: ScanReport,
        preferences: AppPreferences
    ) -> CleanResult {
        let eligible = report.items.filter(\.isAutoClearEligible)
        let result = cleaner.clean(
            items: eligible,
            dryRun: false,
            moveToTrashWhenSupported: preferences.moveToTrashInsteadOfDelete
        )
        if result.freedBytes > 0 && preferences.enableNotifications {
            notifications.notify(
                title: "SiliconClear Auto-Clean",
                body: "Dibebaskan \(ByteFormatting.string(result.freedBytes)) (\(result.removedItemCount) item aman)."
            )
        }
        return result
    }
}
