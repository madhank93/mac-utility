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
        if o.pointer && o.autoUnlockSeconds == nil { o.autoUnlockSeconds = 120 }
        return o
    }

    enum Keys {
        static let keyboard = "kc.lockKeyboard"
        static let pointer = "kc.lockPointer"
        static let display = "kc.display"
        static let hold = "kc.holdSeconds"
        static let auto = "kc.autoUnlockSeconds"   // 0 = off
        static let countdown = "kc.countdownSeconds"
    }
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case dim, black, white, pill
    var id: String { rawValue }
}
