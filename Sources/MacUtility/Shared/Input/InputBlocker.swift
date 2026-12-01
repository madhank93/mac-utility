import Carbon.HIToolbox
import CoreGraphics
import Foundation
import IOKit.hidsystem

enum InputBlockerError: Error { case tapCreateFailed }

enum BlockPolicy {
    /// NSEvent.EventType raw values with no CGEventType case: systemDefined (media,
    /// brightness, backlight keys).
    static let keyboardRaw: Set<UInt32> = [10, 12, 14]  // keyDown, flagsChanged, systemDefined
    /// Mouse buttons/moves/drags 1-7, scroll 22, tablet 23-24, other mouse 25-27,
    /// rotate 18, begin/end gesture 19-20, gesture 29, magnify 30, swipe 31,
    /// smart magnify 32, quick look 33, pressure 34.
    static let pointerRaw: Set<UInt32> = Set(1...7).union([18, 19, 20, 22, 23, 24, 25, 26, 27, 29, 30, 31, 32, 33, 34])

    /// Pure decision, unit-testable. true = swallow the event.
    static func shouldBlock(_ type: CGEventType, options: LockOptions, isAccessibilityInjected: Bool) -> Bool {
        if isAccessibilityInjected { return false }
        let raw = type.rawValue
        // keyUp (11) always passes: releases keys held when the lock began (M1).
        if options.keyboard && keyboardRaw.contains(raw) { return true }
        if options.pointer && pointerRaw.contains(raw) { return true }
        return false
    }

    /// Relay (S9): keyboard step advances on a click, trackpad step on Space. The advancing event is swallowed.
    static func advancesRelay(_ type: CGEventType, keyCode: UInt16, step: RelayStep?) -> Bool {
        switch step {
        case .keyboard?: type == .leftMouseDown
        case .trackpad?: type == .keyDown && Int(keyCode) == kVK_Space
        case .screen?, nil: false
        }
    }

    /// Coverage counts presses only, so releasing modifiers held at lock time (the start hotkey) doesn't count.
    static func isKeyPress(_ type: CGEventType, keyCode: UInt16, flags: CGEventFlags) -> Bool {
        guard type == .flagsChanged else { return type == .keyDown }
        // Per-side device bits (NX_DEVICE*KEYMASK): with both shifts held, releasing one keeps .maskShift set.
        let bit: UInt64
        switch Int(keyCode) {
        case kVK_Control: bit = 0x1
        case kVK_Shift: bit = 0x2
        case kVK_RightShift: bit = 0x4
        case kVK_Command: bit = 0x8
        case kVK_RightCommand: bit = 0x10
        case kVK_Option: bit = 0x20
        case kVK_RightOption: bit = 0x40
        case kVK_RightControl: bit = 0x2000
        case kVK_Function: bit = CGEventFlags.maskSecondaryFn.rawValue
        case kVK_CapsLock: return true   // the flag reflects lock state, not the key
        default: return false
        }
        return flags.rawValue & bit != 0
    }

    static let mask: CGEventMask = keyboardRaw.union(pointerRaw).union([11])
        .reduce(0) { $0 | (CGEventMask(1) << CGEventMask($1)) }
}

final class InputBlocker {
    var onKeyDown: ((UInt16) -> Void)?
    var onUnlockButton: ((Bool) -> Void)?
    var onTapFailed: (() -> Void)?
    var onRelayAdvance: ((RelayStep) -> Void)?

    private let lock = NSLock()
    private var tap: CFMachPort?
    private var options = LockOptions()
    private var eatingMouseUp = false
    private var passNextMouseUp = false
    private var passButtonUps: Set<Int64> = []
    private var eatRelayMouseUp = false
    private var stopping = false
    private var restored = false
    private var capsLockAtStart: Bool?
    // Watchdog state, read on the tap thread so unlock works even if main hangs.
    private var leftDownAt: TimeInterval?
    private var hardDeadline: TimeInterval = .infinity
    private var eatDeadline: TimeInterval = .infinity
    /// Monotonic, so a wall-clock change can't stretch or cut a lock.
    static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    init() {}

    func start(options: LockOptions) throws {
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: BlockPolicy.mask, callback: tapCallback, userInfo: me)
            ?? CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                 eventsOfInterest: BlockPolicy.mask, callback: tapCallback, userInfo: me)
        else { throw InputBlockerError.tapCreateFailed }

        lock.lock()
        self.tap = tap
        self.options = options
        eatingMouseUp = false
        eatRelayMouseUp = false
        stopping = false
        restored = false
        leftDownAt = nil
        eatDeadline = .infinity
        // Auto-unlock runs on main; this backstop fires if main never gets to it.
        hardDeadline = options.autoUnlockSeconds.map { Self.now() + $0 + 15 } ?? .infinity
        // M2: a button already down at lock time gets its release delivered.
        passNextMouseUp = CGEventSource.buttonState(.hidSystemState, button: .left)
        passButtonUps = Set((1...4).compactMap { n -> Int64? in
            guard let b = CGMouseButton(rawValue: UInt32(n)), CGEventSource.buttonState(.hidSystemState, button: b) else { return nil }
            return Int64(n)
        })
        lock.unlock()
        capsLockAtStart = Self.capsLock()

        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            teardown(expected: true)
            throw InputBlockerError.tapCreateFailed
        }
        // F2: own thread + run loop, so a hung main thread cannot stall the tap.
        let thread = Thread { [self] in
            let rl = CFRunLoopGetCurrent()
            CFRunLoopAddSource(rl, source, .commonModes)
            let watchdog = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 0.25, 0.25, 0, 0) { [self] _ in
                if !checkWatchdog(tap) { CFRunLoopStop(rl) }
            }
            CFRunLoopAddTimer(rl, watchdog, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            // The watchdog timer keeps the loop alive, so it stops the loop itself
            // once the tap is torn down or invalidated by the OS (F4).
            CFRunLoopRun()
            CFRunLoopTimerInvalidate(watchdog)
            lock.lock(); let expected = stopping; lock.unlock()
            if !expected { DispatchQueue.main.async { self.onTapFailed?() } }
        }
        thread.name = "InputBlocker"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop(swallowNextMouseUp: Bool) {
        // Only eat a release that is still coming; one already blocked would make us eat the next click's.
        let swallowNextMouseUp = swallowNextMouseUp && CGEventSource.buttonState(.hidSystemState, button: .left)
        lock.lock()
        let active = tap != nil && !stopping && !eatingMouseUp
        if active && swallowNextMouseUp { eatingMouseUp = true }
        lock.unlock()
        guard active else { return }
        // Modifiers are reset now, not at final teardown, so a session started
        // right after this one never gets this one's reset.
        if swallowNextMouseUp {
            // Eat until the button is really released; the watchdog caps the wait.
            // The tap stays up, but our posted reset carries our pid and passes as injected.
            lock.lock(); eatDeadline = Self.now() + 10; lock.unlock()
            restoreModifiers()
            // Released between the check above and arming: nothing left to eat, and staying
            // armed would swallow the next real click's mouse-up.
            if !CGEventSource.buttonState(.hidSystemState, button: .left) { teardown(expected: true) }
        } else {
            teardown(expected: true)
            restoreModifiers()
        }
    }

    /// Main-independent failsafe: runs on the tap thread every 0.25 s.
    /// Returns false when the tap is gone and the thread's run loop should end.
    private func checkWatchdog(_ port: CFMachPort) -> Bool {
        let now = Self.now()
        lock.lock()
        let alive = tap != nil && CFMachPortIsValid(port)
        // While eating the session has already ended; only the eat cap applies.
        let eating = eatingMouseUp
        // Physical button state too: a mouse-up missed while the tap was disabled leaves leftDownAt stale.
        let heldTooLong = !eating && (leftDownAt.map { now - $0 > options.holdToUnlockSeconds + 2 } ?? false)
            && CGEventSource.buttonState(.hidSystemState, button: .left)
        let expired = !eating && now > hardDeadline
        let eatDone = eating && now > eatDeadline
        lock.unlock()
        guard alive else { return false }
        if eatDone { teardown(expected: true); return false }
        if heldTooLong || expired {
            // Main should have ended the session already; it's stuck, so free input ourselves.
            teardown(expected: false)
            restoreModifiers()
            return false
        }
        return true
    }

    /// expected=false makes the tap thread report onTapFailed, so the session
    /// cleans up once main recovers.
    private func teardown(expected: Bool) {
        lock.lock()
        guard let tap = self.tap else { lock.unlock(); return }
        self.tap = nil
        stopping = expected
        lock.unlock()
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
    }

    private func restoreModifiers() {
        lock.lock()
        let already = restored
        restored = true
        lock.unlock()
        guard !already else { return }
        // M1: clear modifiers whose key-up the system never saw.
        if let clear = CGEvent(source: nil) {
            clear.type = .flagsChanged
            clear.flags = []
            clear.post(tap: .cghidEventTap)
        }
        // I3: Caps Lock may toggle in hardware even while its event is swallowed.
        if let before = capsLockAtStart, Self.capsLock() != before { Self.setCapsLock(before) }
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock(); let tap = self.tap; lock.unlock()
            guard let tap else { return event }
            CGEvent.tapEnable(tap: tap, enable: true)
            lock.lock(); let tornDown = self.tap == nil; lock.unlock()
            if !tornDown && !CGEvent.tapIsEnabled(tap: tap) { DispatchQueue.main.async { self.onTapFailed?() } }
            return event
        }

        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        lock.lock()
        let options = self.options, eating = eatingMouseUp
        // A new press means the release we were waiting on was lost (e.g. while the tap was disabled).
        if type == .leftMouseDown { passNextMouseUp = false }
        if type == .rightMouseDown || type == .otherMouseDown { passButtonUps.remove(button) }
        var passMouseUp = type == .leftMouseUp && passNextMouseUp
        if passMouseUp { passNextMouseUp = false }
        if type == .rightMouseUp || type == .otherMouseUp { passMouseUp = passButtonUps.remove(button) != nil }
        lock.unlock()

        if eating {
            if type == .leftMouseDragged { return nil }
            if type == .leftMouseDown { teardown(expected: true); return event }
            guard type == .leftMouseUp else { return event }
            teardown(expected: true)
            return nil
        }

        // The step changes here, under the lock, so the next event (e.g. the click's
        // mouse-up) is already judged by the new step's options.
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        lock.lock()
        var advancedTo: RelayStep?
        if let step = self.options.relayStep, let next = step.next,
           BlockPolicy.advancesRelay(type, keyCode: code, step: step) {
            self.options.enter(next)
            if type == .leftMouseDown { eatRelayMouseUp = true }
            advancedTo = next
        }
        let eatRelayUp = type == .leftMouseUp && eatRelayMouseUp
        if eatRelayUp { eatRelayMouseUp = false }
        lock.unlock()
        if let next = advancedTo {
            DispatchQueue.main.async { self.onRelayAdvance?(next) }
            return nil
        }
        if eatRelayUp { return nil }

        // Relay steps 1-2 end only by timer: a wiped trackpad must not unlock or trip the hold watchdog.
        let holdUnlocks = options.relayStep == nil || options.relayStep == .screen
        if holdUnlocks && (type == .leftMouseDown || type == .leftMouseUp) {
            lock.lock(); leftDownAt = type == .leftMouseDown ? Self.now() : nil; lock.unlock()
        }

        switch type {
        case .keyDown, .flagsChanged:   // modifiers, caps and fn only send flagsChanged
            if BlockPolicy.isKeyPress(type, keyCode: code, flags: event.flags) {
                DispatchQueue.main.async { self.onKeyDown?(code) }
            }
        case .leftMouseDown, .leftMouseUp:
            let down = type == .leftMouseDown
            if holdUnlocks { DispatchQueue.main.async { self.onUnlockButton?(down) } }
        default: break
        }
        if passMouseUp { return event }

        // I10: hardware events carry source pid 0; anything posted by a process
        // (Voice Control, Switch Control, Keyboard Viewer) has its pid.
        // ponytail: also passes user-space drivers that post CGEvents; add a bundle allowlist if one leaks.
        let injected = event.getIntegerValueField(.eventSourceUnixProcessID) != 0
        return BlockPolicy.shouldBlock(type, options: options, isAccessibilityInjected: injected) ? nil : event
    }

    private static func withHIDSystem<T>(_ body: (io_connect_t) -> T?) -> T? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &conn) == KERN_SUCCESS else { return nil }
        defer { IOServiceClose(conn) }
        return body(conn)
    }

    private static func capsLock() -> Bool? {
        withHIDSystem { conn in
            var state = false
            return IOHIDGetModifierLockState(conn, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS ? state : nil
        }
    }

    private static func setCapsLock(_ on: Bool) {
        _ = withHIDSystem { IOHIDSetModifierLockState($0, Int32(kIOHIDCapsLockState), on) }
    }
}

private func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                         userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let blocker = Unmanaged<InputBlocker>.fromOpaque(userInfo).takeUnretainedValue()
    return blocker.handle(type, event).map { Unmanaged.passUnretained($0) }
}
