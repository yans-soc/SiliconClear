import Foundation
import UserNotifications

public final class NotificationService: @unchecked Sendable {
    public init() {}

    public func requestPermissionIfBundled() {
        guard isRunningInsideAppBundle() else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    public func notify(title: String, body: String) {
        if isRunningInsideAppBundle() {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request)
            return
        }

        // Fallback via osascript using positional argv (zero AppleScript string interpolation / injection)
        let script = """
        on run argv
            display notification (item 2 of argv) with title (item 1 of argv)
        end run
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script, "--", title, body]
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
    }

    private func isRunningInsideAppBundle() -> Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }
}
