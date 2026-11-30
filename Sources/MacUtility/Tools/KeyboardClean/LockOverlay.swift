import AppKit
import SwiftUI

/// Covers every screen with a LockView panel while a cleaning session runs.
@MainActor final class LockOverlay {
    private let session: CleaningSession
    private var panels: [NSPanel] = []
    private var screenObserver: NSObjectProtocol?

    private static let pillSize = NSSize(width: 220, height: 40)

    init(session: CleaningSession) {
        self.session = session
    }

    func show() {
        guard screenObserver == nil else { return }
        rebuildPanels()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildPanels() }
        }
    }

    func hide() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }

    /// Rebuilding on any screen change covers added, removed and resized displays alike.
    private func rebuildPanels() {
        panels.forEach { $0.orderOut(nil) }
        let primary = NSScreen.screens.first   // the menu-bar screen
        panels = NSScreen.screens.map { makePanel(for: $0, isPrimary: $0 == primary) }
        panels.forEach { $0.orderFrontRegardless() }
    }

    private func makePanel(for screen: NSScreen, isPrimary: Bool) -> NSPanel {
        let panel = NSPanel(contentRect: frame(on: screen),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = false
        panel.hidesOnDeactivate = false     // the app is usually not frontmost while locked
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.contentView = FirstMouseHostingView(rootView: LockView(session: session, isPrimaryScreen: isPrimary))
        panel.setFrame(frame(on: screen), display: false)
        return panel
    }

    private func frame(on screen: NSScreen) -> NSRect {
        guard session.options.display == .pill else { return screen.frame }
        // Below the notch (safeAreaInsets) and the menu bar (visibleFrame), whichever is lower.
        let f = screen.frame, s = Self.pillSize
        let top = min(f.maxY - screen.safeAreaInsets.top, screen.visibleFrame.maxY)
        return NSRect(x: f.midX - s.width / 2, y: top - s.height - 8,
                      width: s.width, height: s.height)
    }
}

/// The panel never becomes key, so without first-mouse a click on LockView's buttons
/// would be swallowed as an activation click.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
