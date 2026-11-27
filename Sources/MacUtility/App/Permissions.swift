import AppKit
import ApplicationServices

enum Permissions {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func prompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// P3: a translocated or loose copy gets a TCC grant that won't follow the app once it's moved.
    static var shouldMoveToApplications: Bool {
        let path = Bundle.main.bundlePath
        return path.contains("/AppTranslocation/") || !path.contains("/Applications/")
    }

    static func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
}

/// TCC posts no notification when Accessibility is granted, so poll while onboarding is on screen.
@MainActor final class TrustMonitor: ObservableObject {
    @Published private(set) var isTrusted = Permissions.isTrusted
    private var timer: Timer?

    func startPolling() {
        guard timer == nil, !isTrusted else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        isTrusted = Permissions.isTrusted
        if isTrusted { stopPolling() }
    }
}
