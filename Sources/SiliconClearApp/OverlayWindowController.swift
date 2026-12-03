import AppKit
import CoreGraphics
import SiliconClearCore
import SwiftUI

@MainActor
final class OverlayWindowController {
    private var panel: NSPanel?
    private weak var state: AppState?
    private var lastCorner: OverlayCorner?
    private var hadCustomOrigin = false
    private var lastShouldShow = false
    private var lastIsPinned = false
    nonisolated(unsafe) private var moveObserver: NSObjectProtocol?
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?
    nonisolated(unsafe) private var spaceObserver: NSObjectProtocol?
    nonisolated(unsafe) private var appActivateObserver: NSObjectProtocol?
    private var isProgrammaticMove = false

    var currentOrigin: NSPoint? {
        panel?.frame.origin
    }

    func applyAppearance(mode: AppAppearanceMode) {
        panel?.appearance = NSAppearance(named: mode == .light ? .aqua : .darkAqua)
    }

    func syncVisibility(
        shouldShow: Bool,
        corner: OverlayCorner,
        customOrigin: NSPoint?,
        isPinned: Bool,
        state: AppState,
        onRestoreDashboard: @escaping @MainActor () -> Void
    ) {
        self.state = state
        self.lastShouldShow = shouldShow
        self.lastIsPinned = isPinned

        if shouldShow {
            if panel == nil {
                createPanel(state: state, corner: corner, customOrigin: customOrigin, isPinned: isPinned, onRestoreDashboard: onRestoreDashboard)
            } else if let panel {
                if let customOrigin {
                    if !hadCustomOrigin || panel.frame.origin != customOrigin {
                        isProgrammaticMove = true
                        panel.setFrameOrigin(customOrigin)
                        clampPanelToVisibleScreens(panel)
                        isProgrammaticMove = false
                    }
                } else if !isPinned && (lastCorner != corner || hadCustomOrigin) {
                    positionPanel(panel, corner: corner)
                    lastCorner = corner
                } else {
                    clampPanelToVisibleScreens(panel)
                }
            }
            hadCustomOrigin = (customOrigin != nil)

            if let panel {
                panel.isMovableByWindowBackground = !isPinned
            }
            refreshFullscreenYield()
        } else {
            panel?.orderOut(nil)
        }
    }

    private func createPanel(
        state: AppState,
        corner: OverlayCorner,
        customOrigin: NSPoint?,
        isPinned: Bool,
        onRestoreDashboard: @escaping @MainActor () -> Void
    ) {
        let contentView = OverlayAppearanceHost(
            state: state,
            onRestoreDashboard: onRestoreDashboard,
            onHideOverlay: { [weak self] in
                self?.panel?.orderOut(nil)
                state.isOverlayManuallyShown = false
                state.isOverlayManuallyHidden = true
                state.isOverlayVisible = false
            }
        )

        let hosting = NSHostingController(rootView: contentView)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 158),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: state.preferences.appearanceMode == .light ? .aqua : .darkAqua)
        panel.contentViewController = hosting
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = !isPinned
        panel.hidesOnDeactivate = false

        if let customOrigin {
            isProgrammaticMove = true
            panel.setFrameOrigin(customOrigin)
            clampPanelToVisibleScreens(panel)
            isProgrammaticMove = false
        } else {
            positionPanel(panel, corner: corner)
        }
        self.lastCorner = corner
        self.panel = panel

        let center = NotificationCenter.default
        if let moveObserver { center.removeObserver(moveObserver) }
        moveObserver = center.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, let panel = self.panel, !self.isProgrammaticMove else { return }
                state.saveOverlayCustomPosition(panel.frame.origin)
            }
        }

        if let screenObserver { center.removeObserver(screenObserver) }
        screenObserver = center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, let panel = self.panel else { return }
                let hasCustom = self.state?.preferences.overlayCustomX != nil && self.state?.preferences.overlayCustomY != nil
                if !hasCustom && !self.lastIsPinned, let corner = self.lastCorner {
                    self.positionPanel(panel, corner: corner)
                } else {
                    self.clampPanelToVisibleScreens(panel)
                }
                self.refreshFullscreenYield()
            }
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        if let spaceObserver { wsCenter.removeObserver(spaceObserver) }
        spaceObserver = wsCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshFullscreenYield()
            }
        }

        if let appActivateObserver { wsCenter.removeObserver(appActivateObserver) }
        appActivateObserver = wsCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshFullscreenYield()
            }
        }
    }

    private func refreshFullscreenYield() {
        guard lastShouldShow, let panel else { return }
        if Self.isOtherAppFullscreen() {
            panel.orderOut(nil)
            return
        }
        if lastIsPinned {
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces]
        }
        panel.orderFrontRegardless()
    }

    /// Detects whether another foreground app currently occupies the entire display (fullscreen / borderless video/game)
    /// so the overlay yields cleanly and never blocks fullscreen content.
    private static func isOtherAppFullscreen() -> Bool {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return false
        }
        let pid = frontApp.processIdentifier
        guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screenFrames = NSScreen.screens.map(\.frame)
        for info in windowList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? Int32, ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            if MultiDisplayGeometry.doesQuartzWindowCoverScreen(windowBounds: bounds, appKitScreenFrames: screenFrames) {
                return true
            }
        }
        return false
    }

    private func positionPanel(_ panel: NSPanel, corner: OverlayCorner) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let origin = MultiDisplayGeometry.cornerOrigin(
            panelSize: panel.frame.size,
            visibleFrame: screen.visibleFrame,
            corner: corner,
            margin: 16
        )
        isProgrammaticMove = true
        panel.setFrameOrigin(origin)
        isProgrammaticMove = false
    }

    private func clampPanelToVisibleScreens(_ panel: NSPanel) {
        let screens = NSScreen.screens
        guard let primary = NSScreen.main ?? screens.first else { return }
        let clamped = MultiDisplayGeometry.clampedPanelOrigin(
            panelSize: panel.frame.size,
            currentOrigin: panel.frame.origin,
            visibleFrames: screens.map(\.visibleFrame),
            fallbackVisibleFrame: primary.visibleFrame,
            margin: 12
        )
        if clamped != panel.frame.origin {
            isProgrammaticMove = true
            panel.setFrameOrigin(clamped)
            isProgrammaticMove = false
        }
    }

    deinit {
        let center = NotificationCenter.default
        if let moveObserver { center.removeObserver(moveObserver) }
        if let screenObserver { center.removeObserver(screenObserver) }
        let wsCenter = NSWorkspace.shared.notificationCenter
        if let spaceObserver { wsCenter.removeObserver(spaceObserver) }
        if let appActivateObserver { wsCenter.removeObserver(appActivateObserver) }
    }
}

/// Bridges SwiftUI Dashboard window lifecycle (minimize / deminiaturize / close) to AppState.
struct DashboardWindowObserver: NSViewRepresentable {
    var state: AppState

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                context.coordinator.attach(to: window, state: state)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                context.coordinator.attach(to: window, state: state)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator {
        private weak var observedWindow: NSWindow?
        nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []

        func attach(to window: NSWindow, state: AppState) {
            let mode = state.preferences.appearanceMode
            window.appearance = NSAppearance(named: mode == .light ? .aqua : .darkAqua)
            window.backgroundColor = SCSemanticColors.forMode(mode, theme: state.preferences.selectedTheme).shellNSColor
            guard observedWindow !== window else { return }
            observedWindow = window
            window.isOpaque = true
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            state.dashboardWindow = window
            state.isDashboardVisible = window.isVisible
            state.isDashboardMinimized = window.isMiniaturized

            let center = NotificationCenter.default
            tokens.forEach { center.removeObserver($0) }
            tokens.removeAll()

            tokens.append(center.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main) { _ in
                Task { @MainActor in
                    state.isDashboardMinimized = true
                    state.updateOverlayVisibility()
                }
            })

            tokens.append(center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main) { _ in
                Task { @MainActor in
                    state.isDashboardMinimized = false
                    state.isDashboardVisible = true
                    state.updateOverlayVisibility()
                }
            })

            tokens.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                Task { @MainActor in
                    state.isDashboardVisible = false
                    state.updateOverlayVisibility()
                }
            })

            tokens.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { _ in
                Task { @MainActor in
                    state.isDashboardVisible = true
                    state.isDashboardMinimized = false
                    state.updateOverlayVisibility()
                }
            })
        }

        deinit {
            let center = NotificationCenter.default
            tokens.forEach { center.removeObserver($0) }
        }
    }
}

private struct OverlayAppearanceHost: View {
    @Bindable var state: AppState
    var onRestoreDashboard: () -> Void
    var onHideOverlay: () -> Void

    var body: some View {
        let mode = state.preferences.appearanceMode
        FloatingOverlayView(
            state: state,
            onRestoreDashboard: onRestoreDashboard,
            onHideOverlay: onHideOverlay
        )
        .environment(\.scColors, SCSemanticColors.forMode(mode, theme: state.preferences.selectedTheme))
        .preferredColorScheme(mode == .light ? .light : .dark)
    }
}
