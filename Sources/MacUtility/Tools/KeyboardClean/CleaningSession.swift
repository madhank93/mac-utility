import AppKit
import Carbon
import IOKit.pwr_mgt

/// One keyboard-clean session: countdown, lock, unlock. Every exit path goes
/// through `finish`, so input is never left blocked by a half-torn-down session.
@MainActor final class CleaningSession: ObservableObject {
    static let shared = CleaningSession()

    enum Phase: Equatable { case idle, countdown(Int), locked }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var touchedKeys: Set<UInt16> = []
    @Published private(set) var holdProgress: Double = 0
    @Published private(set) var remainingSeconds: Double?
    @Published var lastError: String?
    @Published private(set) var options = LockOptions()
    private(set) var lastEndedAt: Date?
    static let urlStartCooldown: TimeInterval = 10

    private var blocker: InputBlocker?
    private var overlay: LockOverlay?
    private var countdownTimer: Timer?
    private var tickTimer: Timer?
    private var holdTimer: Timer?
    private var assertionID: IOPMAssertionID = 0
    /// runModal spins the run loop, so the hotkey could otherwise start a session behind the alert.
    private var alerting = false
    private var inputSource: TISInputSource?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    func start(options: LockOptions = .fromDefaults()) {
        guard phase == .idle, !alerting else { return }
        // Without the grant the tap can't start; say so now instead of after a countdown.
        guard Permissions.isTrusted else { fail(Self.needsAccessibility); return }
        if let message = secureInputMessage(options) { fail(message); return }
        lastError = nil
        var options = options
        options.enforceAutoUnlock()
        self.options = options
        touchedKeys = []
        holdProgress = 0
        remainingSeconds = nil
        observeSystemState()

        let overlay = LockOverlay(session: self)
        self.overlay = overlay
        overlay.show()

        var n = options.countdownSeconds
        guard n > 0 else { lock(); return }
        phase = .countdown(n)
        countdownTimer = Self.timer(1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                n -= 1
                if n > 0 { self.phase = .countdown(n) } else { self.lock() }
            }
        }
    }

    func end() { finish(swallowNextMouseUp: false) }

    private func lock() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        // Secure input may have come on during the countdown.
        if let message = secureInputMessage(options) { end(); fail(message); return }

        let blocker = InputBlocker()
        // Callbacks queued by a previous session's blocker must not touch this one.
        blocker.onKeyDown = { [weak self, weak blocker] code in
            MainActor.assumeIsolated {
                guard let self, self.blocker === blocker else { return }
                self.touchedKeys.insert(code)
            }
        }
        blocker.onUnlockButton = { [weak self, weak blocker] down in
            MainActor.assumeIsolated {
                guard let self, self.blocker === blocker else { return }
                self.unlockButton(down)
            }
        }
        blocker.onRelayAdvance = { [weak self, weak blocker] step in
            MainActor.assumeIsolated {
                guard let self, self.blocker === blocker else { return }
                self.advance(to: step)
            }
        }
        blocker.onTapFailed = { [weak self, weak blocker] in
            MainActor.assumeIsolated {
                guard let self, self.blocker === blocker else { return }
                self.end()
            }
        }
        do {
            try blocker.start(options: options)
        } catch {
            end()
            // P2: trusted yet the tap fails = a stale grant from an earlier signature.
            fail(Permissions.isTrusted
                 ? "Couldn't start the input lock. Re-grant Accessibility: remove Mac Utility from the list, then add it again."
                 : Self.needsAccessibility)
            return
        }
        self.blocker = blocker
        phase = .locked
        inputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()

        IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Keyboard cleaning in progress" as CFString,
            &assertionID)

        let deadline = options.autoUnlockSeconds.map { InputBlocker.now() + $0 }
        remainingSeconds = options.autoUnlockSeconds
        tickTimer = Self.timer(1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // S1 fallback in case the lock notifications don't arrive.
                if Self.screenIsLocked { self.end(); return }
                // S3: a click (pointer unlocked) can focus a password field mid-lock, hiding keys from the tap.
                if let message = self.secureInputMessage(self.options) { self.end(); self.fail(message); return }
                guard let deadline else { return }
                let left = deadline - InputBlocker.now()
                // M3: a button held at timeout was blocked on the way down, so its release must not click the app below.
                if left <= 0 { self.finish(swallowNextMouseUp: self.options.pointer) } else { self.remainingSeconds = left }
            }
        }
    }

    private static let needsAccessibility =
        "Mac Utility needs Accessibility permission. Grant it in System Settings › Privacy & Security › Accessibility."

    /// S3: with secure input on, the tap never sees keystrokes. Pointer-only locks are unaffected.
    private func secureInputMessage(_ options: LockOptions) -> String? {
        guard options.keyboard, IsSecureEventInputEnabled() else { return nil }
        // kCGSSessionSecureInputPID is undocumented; the holder is often a background app.
        let pid = (CGSessionCopyCurrentDictionary() as? [String: Any])?["kCGSSessionSecureInputPID"] as? Int
        let app = pid.flatMap { NSRunningApplication(processIdentifier: pid_t($0))?.localizedName }
            ?? NSWorkspace.shared.frontmostApplication?.localizedName ?? "Another app"
        return "\(app) has secure keyboard entry on, so keys can't be blocked. Close its password field or turn off Secure Keyboard Entry, then try again."
    }

    /// Starts from the hotkey, menu bar or URL have no panel showing lastError, so alert then.
    private func fail(_ message: String) {
        lastError = message
        // A refused start never locked, so it must not arm the URL cooldown and drop the retry.
        lastEndedAt = nil
        // isVisible stays true behind other apps; only an active app's panel is really seen.
        guard !(NSApp.isActive && NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain })) else { return }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Couldn't start cleaning"
        alert.informativeText = message
        alerting = true
        alert.runModal()
        alerting = false
    }

    private static var screenIsLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// .common mode so timers keep firing during menu/drag tracking.
    private static func timer(_ interval: TimeInterval, _ body: @escaping @Sendable () -> Void) -> Timer {
        let t = Timer(timeInterval: interval, repeats: true) { _ in body() }
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    /// Mirrors the step the tap thread already applied; never moves backwards.
    private func advance(to step: RelayStep) {
        guard phase == .locked, let cur = options.relayStep, step.rawValue > cur.rawValue else { return }
        options.enter(step)
    }

    private func unlockButton(_ down: Bool) {
        guard phase == .locked else { return }
        holdTimer?.invalidate()
        holdTimer = nil
        holdProgress = 0
        guard down else { return }
        let start = Date()
        let hold = max(options.holdToUnlockSeconds, 0.1)
        var ticks = 0
        holdTimer = Self.timer(1.0 / 30) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let elapsed = -start.timeIntervalSinceNow
                if Int(elapsed) > ticks {
                    ticks = Int(elapsed)
                    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                }
                self.holdProgress = min(elapsed / hold, 1)
                // M3: the button is still down; its mouse-up must not click the app below.
                // An unlocked pointer let the mouse-down through, so its mouse-up must follow it.
                if self.holdProgress >= 1 { self.finish(swallowNextMouseUp: self.options.pointer) }
            }
        }
    }

    private func finish(swallowNextMouseUp: Bool) {
        guard phase != .idle || overlay != nil || blocker != nil else { return }
        blocker?.stop(swallowNextMouseUp: swallowNextMouseUp)
        blocker = nil
        overlay?.hide()
        overlay = nil
        for t in [countdownTimer, tickTimer, holdTimer] { t?.invalidate() }
        countdownTimer = nil
        tickTimer = nil
        holdTimer = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        distributedObservers.forEach(DistributedNotificationCenter.default().removeObserver)
        workspaceObservers = []
        distributedObservers = []
        // I13: a cloth can switch input source via paths the tap misses.
        if let src = inputSource, let cur = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
           Self.sourceID(cur) != Self.sourceID(src) {
            TISSelectInputSource(src)
        }
        inputSource = nil
        holdProgress = 0
        remainingSeconds = nil
        lastEndedAt = Date()
        phase = .idle
    }

    private static func sourceID(_ src: TISInputSource) -> String? {
        TISGetInputSourceProperty(src, kTISPropertyInputSourceID)
            .map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String }
    }

    /// S1/S4: at the lock screen or in another user session the tap no longer
    /// applies, so wiping would type into the password field.
    private func observeSystemState() {
        let handler: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.end() }
        }
        let ws = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ].map { ws.addObserver(forName: $0, object: nil, queue: .main, using: handler) }
        distributedObservers = [
            DistributedNotificationCenter.default().addObserver(
                forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: handler)
        ]
    }
}
