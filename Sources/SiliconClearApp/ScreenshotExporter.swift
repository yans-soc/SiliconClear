import AppKit
import SiliconClearCore
import SwiftUI

@MainActor
enum ScreenshotExporter {
    static func exportAll(to directoryPath: String) {
        let outDir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)

        let state = AppState()
        state.refreshTelemetry()
        state.scanReport = JunkScanner().scanAll(preferences: state.preferences)
        state.topProcesses = MemoryMonitor().topProcesses(limit: 12)
        state.statusBanner = "Scan selesai. \(ByteFormatting.string(state.scanReport?.safeReclaimableBytes ?? 0)) dapat dibersihkan dengan aman."

        RunLoop.main.run(until: Date().addingTimeInterval(0.35))

        for mode in [AppAppearanceMode.dark, AppAppearanceMode.light] {
            let prefix = mode.rawValue
            let colors = SCSemanticColors.forMode(mode, theme: state.preferences.selectedTheme)
            let scheme: ColorScheme = mode == .light ? .light : .dark
            let nsAppAppearance = NSAppearance(named: mode == .light ? .aqua : .darkAqua)
            NSApp.appearance = nsAppAppearance

            var prefsCopy = state.preferences
            prefsCopy.appearanceMode = mode
            state.preferences = prefsCopy

            state.selectedTabName = DashboardTab.memory.rawValue
            render(
                view: DashboardView(state: state, initialTab: .memory)
                    .environment(\.scColors, colors)
                    .preferredColorScheme(scheme),
                size: NSSize(width: 1280, height: 860),
                appearance: nsAppAppearance,
                bgColor: colors.shellNSColor,
                to: outDir.appendingPathComponent("\(prefix)-01-ram-pressure.jpg")
            )

            state.selectedTabName = DashboardTab.automation.rawValue
            render(
                view: DashboardView(state: state, initialTab: .automation)
                    .environment(\.scColors, colors)
                    .preferredColorScheme(scheme),
                size: NSSize(width: 1280, height: 920),
                appearance: nsAppAppearance,
                bgColor: colors.shellNSColor,
                to: outDir.appendingPathComponent("\(prefix)-02-settings-features.jpg")
            )

            state.selectedTabName = DashboardTab.cleaner.rawValue
            render(
                view: DashboardView(state: state, initialTab: .cleaner)
                    .environment(\.scColors, colors)
                    .preferredColorScheme(scheme),
                size: NSSize(width: 1280, height: 820),
                appearance: nsAppAppearance,
                bgColor: colors.shellNSColor,
                to: outDir.appendingPathComponent("\(prefix)-03-cleaner.jpg")
            )

            state.selectedTabName = DashboardTab.storage.rawValue
            render(
                view: DashboardView(state: state, initialTab: .storage)
                    .environment(\.scColors, colors)
                    .preferredColorScheme(scheme),
                size: NSSize(width: 1280, height: 760),
                appearance: nsAppAppearance,
                bgColor: colors.shellNSColor,
                to: outDir.appendingPathComponent("\(prefix)-04-storage.jpg")
            )

            state.selectedTabName = DashboardTab.history.rawValue
            render(
                view: DashboardView(state: state, initialTab: .history)
                    .environment(\.scColors, colors)
                    .preferredColorScheme(scheme),
                size: NSSize(width: 1280, height: 720),
                appearance: nsAppAppearance,
                bgColor: colors.shellNSColor,
                to: outDir.appendingPathComponent("\(prefix)-05-history.jpg")
            )

            render(
                view: FloatingOverlayView(state: state, onRestoreDashboard: {}, onHideOverlay: {})
                    .padding(16)
                    .background(colors.shell)
                    .environment(\.scColors, colors)
                    .preferredColorScheme(scheme),
                size: NSSize(width: 472, height: 192),
                appearance: nsAppAppearance,
                bgColor: colors.shellNSColor,
                to: outDir.appendingPathComponent("\(prefix)-06-floating-overlay.jpg")
            )

            render(
                view: MenuBarView(state: state)
                    .padding(16)
                    .background(colors.shell)
                    .environment(\.scColors, colors)
                    .preferredColorScheme(scheme),
                size: NSSize(width: 412, height: 590),
                appearance: nsAppAppearance,
                bgColor: colors.shellNSColor,
                to: outDir.appendingPathComponent("\(prefix)-07-menubar-popover.jpg")
            )
        }
    }

    private static func render<V: View>(
        view: V,
        size: NSSize,
        appearance: NSAppearance?,
        bgColor: NSColor,
        to url: URL
    ) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = bgColor
        window.isOpaque = true
        window.appearance = appearance

        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = appearance
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.18))

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)

        if let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) {
            try? jpegData.write(to: url)
            print("Saved: \(url.path)")
        }
        window.orderOut(nil)
    }
}
