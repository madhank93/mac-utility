import Foundation

/// What a cleaning session locks and how it ends. Snapshot taken at start;
/// changing settings mid-session has no effect until the next session.
struct LockOptions: Equatable {
    var keyboard = true
    var pointer = true          // trackpad, mouse, tablet
    var display: DisplayMode = .dim
    var holdToUnlockSeconds: Double = 3
    /// nil = no timer. Forced non-nil while pointer is locked (F5).
    var autoUnlockSeconds: Double? = 120
    var countdownSeconds: Int = 3
    /// Non-nil = relay clean (S9); keyboard, pointer and display then follow the step.
    var relayStep: RelayStep?

    mutating func enter(_ step: RelayStep) {
        relayStep = step
        keyboard = true
        pointer = step != .keyboard
        display = step == .screen ? .black : .dim
    }

    /// F5: a locked pointer (relay locks it from step 2) may make hold-to-unlock impossible.
    /// Values are capped to the panel's choices: defaults are writable by any process, and the
    /// watchdog backstops scale with them, so a huge value would lock the user out.
    mutating func enforceAutoUnlock() {
        if (pointer || relayStep != nil) && autoUnlockSeconds == nil { autoUnlockSeconds = 120 }
        if let a = autoUnlockSeconds, !(a <= 300) { autoUnlockSeconds = 300 }   // also catches NaN
        let h = holdToUnlockSeconds
        if !(1...10).contains(h) { holdToUnlockSeconds = h > 10 ? 10 : 3 }
    }

    static func fromDefaults(_ d: UserDefaults = .standard) -> LockOptions {
        var o = LockOptions()
        if d.object(forKey: Keys.keyboard) != nil { o.keyboard = d.bool(forKey: Keys.keyboard) }
        if d.object(forKey: Keys.pointer) != nil { o.pointer = d.bool(forKey: Keys.pointer) }
        o.display = DisplayMode(rawValue: d.string(forKey: Keys.display) ?? "") ?? .dim
        if d.object(forKey: Keys.hold) != nil { o.holdToUnlockSeconds = d.double(forKey: Keys.hold) }
        if d.object(forKey: Keys.auto) != nil {
            let s = d.double(forKey: Keys.auto)
            o.autoUnlockSeconds = s > 0 ? s : nil
        }
        if d.object(forKey: Keys.countdown) != nil { o.countdownSeconds = d.integer(forKey: Keys.countdown) }
        if d.bool(forKey: Keys.relay) { o.enter(.keyboard) }
        o.enforceAutoUnlock()
        return o
    }

    enum Keys {
        static let keyboard = "kc.lockKeyboard"
        static let pointer = "kc.lockPointer"
        static let display = "kc.display"
        static let hold = "kc.holdSeconds"
        static let auto = "kc.autoUnlockSeconds"   // 0 = off
        static let countdown = "kc.countdownSeconds"
        static let relay = "kc.relay"
    }
}

enum DisplayMode: String {
    case dim, black, white, pill
}

/// Each relay step is advanced by a device that is not being wiped (S9).
enum RelayStep: Int {
    case keyboard = 1, trackpad, screen
    var next: RelayStep? { RelayStep(rawValue: rawValue + 1) }
}
