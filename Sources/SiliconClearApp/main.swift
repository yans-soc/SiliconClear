import AppKit
import Foundation
import SiliconClearCore
import SwiftUI

final class SiliconClearAppDelegate: NSObject, NSApplicationDelegate {
    weak var state: AppState?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Apply persisted appearance before any window is created to eliminate Dark Mode white flash.
        let mode = SettingsStore().loadPreferences().appearanceMode
        NSApp.appearance = NSAppearance(named: mode == .light ? .aqua : .darkAqua)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            Task { @MainActor in
                state?.restoreDashboard()
            }
        }
        return true
    }
}

struct SiliconClearDesktopApp: App {
    @NSApplicationDelegateAdaptor(SiliconClearAppDelegate.self) private var appDelegate
    @State private var state = AppState()

    private var menuBarIcon: String {
        switch state.memorySnapshot.pressureLevel {
        case .critical: return "exclamationmark.triangle.fill"
        case .warning: return "memorychip.fill"
        case .normal, .unknown: return "memorychip"
        }
    }

    var body: some Scene {
        let mode = state.preferences.appearanceMode
        let colors = SCSemanticColors.forMode(mode, theme: state.preferences.selectedTheme)
        let colorScheme: ColorScheme = mode == .light ? .light : .dark

        Window("SiliconClear", id: "dashboard") {
            DashboardView(state: state)
                .environment(\.scColors, colors)
                .preferredColorScheme(colorScheme)
                .task {
                    appDelegate.state = state
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate()
                    state.start()
                }
        }
        .defaultSize(width: 1180, height: 760)

        MenuBarExtra {
            MenuBarView(state: state)
                .environment(\.scColors, colors)
                .preferredColorScheme(colorScheme)
                .task {
                    state.start()
                }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: menuBarIcon)
                if state.preferences.showMemoryInMenuBar {
                    Text("\(state.memorySnapshot.memoryUsedPercent)%")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - CLI Entry Point + GUI Dispatch

enum CLIRunner {
    static func handleIfCLI(arguments: [String]) -> Bool {
        let flags = Set(arguments.dropFirst())
        if let idx = arguments.firstIndex(of: "--render-ui"), idx + 1 < arguments.count {
            let outDir = arguments[idx + 1]
            MainActor.assumeIsolated {
                ScreenshotExporter.exportAll(to: outDir)
            }
            return true
        }
        if flags.contains("--help") || flags.contains("-h") {
            printUsage()
            return true
        }
        if flags.contains("--status") {
            printStatus()
            return true
        }
        if flags.contains("--scan") {
            runScanCLI(cleanSafe: false, dryRun: true)
            return true
        }
        if flags.contains("--clean-safe") {
            let dryRun = flags.contains("--dry-run")
            runScanCLI(cleanSafe: true, dryRun: dryRun)
            return true
        }
        return false
    }

    private static func printUsage() {
        print("""
        SiliconClear (Apple Silicon macOS Utility)
        Usage:
          SiliconClear                  Launch Menu Bar & Dashboard UI
          SiliconClear --status         Print RAM, Memory Pressure, Swap & Disk stats
          SiliconClear --scan           Auto-scan junk & classify safety tiers (no deletion)
          SiliconClear --clean-safe     Clean only Safe (auto-clear eligible) items
          SiliconClear --clean-safe --dry-run   Simulate safe clean without deleting
        """)
    }

    private static func printStatus() {
        let mem = MemoryMonitor().currentSnapshot()
        let disk = DiskStats.currentBootVolumeSnapshot()
        print("Chip: \(mem.chipName) (\(mem.pageSize / 1024) KB page)")
        print("Memory Pressure: \(mem.pressureLevel.label)")
        print("RAM Used: \(ByteFormatting.memoryString(mem.appUsedBytes)) / \(ByteFormatting.memoryString(mem.totalBytes)) (\(mem.memoryUsedPercent)%)")
        print("  Active: \(ByteFormatting.memoryString(mem.activeBytes)) | Wired: \(ByteFormatting.memoryString(mem.wiredBytes)) | Compressed: \(ByteFormatting.memoryString(mem.compressedBytes)) | Purgeable: \(ByteFormatting.memoryString(mem.reclaimableEstimateBytes))")
        print("Swap: \(ByteFormatting.memoryString(mem.swapUsedBytes)) / \(ByteFormatting.memoryString(mem.swapTotalBytes))")
        print("Disk (\(disk.volumeName)): \(ByteFormatting.string(disk.importantAvailableBytes)) available / \(ByteFormatting.string(disk.totalBytes)) total")
    }

    private static func runScanCLI(cleanSafe: Bool, dryRun: Bool) {
        let scanner = JunkScanner()
        let report = scanner.scanAll()
        print("Scan completed in \(report.durationMs) ms — \(report.items.count) items found")
        print("Total Reclaimable: \(ByteFormatting.string(report.totalReclaimableBytes)) | Safe Auto-Clear: \(ByteFormatting.string(report.safeReclaimableBytes))")
        for item in report.items.prefix(20) {
            print("  [\(item.safetyTier.rawValue.uppercased())] \(ByteFormatting.string(item.sizeBytes)) — \(item.name) (\(item.path.path))")
        }
        if cleanSafe {
            let eligible = report.items.filter(\.isAutoClearEligible)
            let result = JunkCleaner().clean(items: eligible, dryRun: dryRun)
            print("\(dryRun ? "[DRY RUN] " : "")Freed: \(ByteFormatting.string(result.freedBytes)) across \(result.removedItemCount) items (\(result.failures.count) failures)")
        }
    }
}

if !CLIRunner.handleIfCLI(arguments: CommandLine.arguments) {
    // Enforce single running GUI instance so overlay/minimize/reopen never spawns a second app
    let currentPID = ProcessInfo.processInfo.processIdentifier
    let bundleID = Bundle.main.bundleIdentifier ?? "com.siliconclear.app"
    let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .first { $0.processIdentifier != currentPID }
    if let existing {
        existing.activate(options: [.activateAllWindows])
        exit(0)
    }
    SiliconClearDesktopApp.main()
}
