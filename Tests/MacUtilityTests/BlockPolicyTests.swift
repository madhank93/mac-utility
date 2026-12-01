import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import MacUtility

struct BlockPolicyTests {
    private func opts(keyboard: Bool, pointer: Bool) -> LockOptions {
        var o = LockOptions()
        o.keyboard = keyboard
        o.pointer = pointer
        return o
    }

    private func raw(_ v: UInt32) -> CGEventType { CGEventType(rawValue: v)! }

    @Test func testKeyboardOnlyLetsPointerThrough() {
        let o = opts(keyboard: true, pointer: false)
        #expect(BlockPolicy.shouldBlock(.keyDown, options: o, isAccessibilityInjected: false))
        #expect(BlockPolicy.shouldBlock(.flagsChanged, options: o, isAccessibilityInjected: false))
        for t: CGEventType in [.mouseMoved, .leftMouseDown, .rightMouseDragged, .scrollWheel, .otherMouseDown] {
            #expect(!BlockPolicy.shouldBlock(t, options: o, isAccessibilityInjected: false), "\(t.rawValue)")
        }
        #expect(!BlockPolicy.shouldBlock(raw(29), options: o, isAccessibilityInjected: false))
    }

    @Test func testPointerOnlyLetsKeysThrough() {
        let o = opts(keyboard: false, pointer: true)
        for t: CGEventType in [.keyDown, .flagsChanged, raw(14)] {
            #expect(!BlockPolicy.shouldBlock(t, options: o, isAccessibilityInjected: false), "\(t.rawValue)")
        }
        for v: UInt32 in [1, 2, 5, 22, 23, 25, 18, 19, 20, 29, 30, 31, 32, 33, 34] {
            #expect(BlockPolicy.shouldBlock(raw(v), options: o, isAccessibilityInjected: false), "\(v)")
        }
    }

    @Test func testKeyUpAlwaysPasses() {
        #expect(!BlockPolicy.shouldBlock(.keyUp, options: opts(keyboard: true, pointer: true), isAccessibilityInjected: false))
    }

    @Test func testSystemDefinedBlockedWithKeyboard() {
        #expect(BlockPolicy.shouldBlock(raw(14), options: opts(keyboard: true, pointer: false), isAccessibilityInjected: false))
    }

    @Test func testAccessibilityInjectedPasses() {
        let o = opts(keyboard: true, pointer: true)
        for t: CGEventType in [.keyDown, .leftMouseDown, raw(14)] {
            #expect(!BlockPolicy.shouldBlock(t, options: o, isAccessibilityInjected: true))
        }
    }

    @Test func testRelayStepsAdvanceOnTheFreeDevice() {
        let space = UInt16(kVK_Space)
        #expect(BlockPolicy.advancesRelay(.leftMouseDown, keyCode: 0, step: .keyboard))
        #expect(!BlockPolicy.advancesRelay(.keyDown, keyCode: space, step: .keyboard))
        #expect(BlockPolicy.advancesRelay(.keyDown, keyCode: space, step: .trackpad))
        #expect(!BlockPolicy.advancesRelay(.keyDown, keyCode: UInt16(kVK_ANSI_A), step: .trackpad))
        #expect(!BlockPolicy.advancesRelay(.leftMouseDown, keyCode: 0, step: .trackpad))
        #expect(!BlockPolicy.advancesRelay(.leftMouseDown, keyCode: 0, step: .screen))
        #expect(!BlockPolicy.advancesRelay(.keyDown, keyCode: space, step: nil))

        var o = LockOptions()
        o.enter(.keyboard)
        #expect(o.keyboard && !o.pointer && o.display == .dim)
        o.enter(RelayStep.keyboard.next!)
        #expect(o.relayStep == .trackpad && o.keyboard && o.pointer && o.display == .dim)
        o.enter(RelayStep.trackpad.next!)
        #expect(o.keyboard && o.pointer && o.display == .black)
        #expect(RelayStep.screen.next == nil)
    }

    @Test func testOnlyModifierPressesCount() {
        let cmd = UInt16(kVK_Command), rShift = UInt16(kVK_RightShift), fn = UInt16(kVK_Function)
        let lCmdDown = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x8)
        let rShiftDown = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x4)
        let lShiftOnly = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x2)
        #expect(BlockPolicy.isKeyPress(.flagsChanged, keyCode: cmd, flags: lCmdDown))
        #expect(!BlockPolicy.isKeyPress(.flagsChanged, keyCode: cmd, flags: []))
        #expect(!BlockPolicy.isKeyPress(.flagsChanged, keyCode: cmd, flags: .maskShift))
        #expect(BlockPolicy.isKeyPress(.flagsChanged, keyCode: rShift, flags: rShiftDown))
        // Releasing right shift while left shift stays held is not a press.
        #expect(!BlockPolicy.isKeyPress(.flagsChanged, keyCode: rShift, flags: lShiftOnly))
        #expect(BlockPolicy.isKeyPress(.flagsChanged, keyCode: fn, flags: .maskSecondaryFn))
        #expect(!BlockPolicy.isKeyPress(.flagsChanged, keyCode: fn, flags: []))
        #expect(BlockPolicy.isKeyPress(.flagsChanged, keyCode: UInt16(kVK_CapsLock), flags: []))
        #expect(BlockPolicy.isKeyPress(.keyDown, keyCode: UInt16(kVK_ANSI_A), flags: []))
        #expect(!BlockPolicy.isKeyPress(.keyUp, keyCode: UInt16(kVK_ANSI_A), flags: []))
    }

    @Test func testRelayAndPointerForceAutoUnlock() {
        var o = LockOptions()
        o.pointer = false
        o.autoUnlockSeconds = nil
        o.enforceAutoUnlock()
        #expect(o.autoUnlockSeconds == nil)
        o.enter(.keyboard)
        o.enforceAutoUnlock()
        #expect(o.autoUnlockSeconds == 120)
    }
}

struct ModifierSideTests {
    // (keyCode, own device bit, opposite side's device bit)
    @Test(arguments: [
        (kVK_Control, 0x1, 0x2000), (kVK_RightControl, 0x2000, 0x1),
        (kVK_Shift, 0x2, 0x4), (kVK_RightShift, 0x4, 0x2),
        (kVK_Command, 0x8, 0x10), (kVK_RightCommand, 0x10, 0x8),
        (kVK_Option, 0x20, 0x40), (kVK_RightOption, 0x40, 0x20),
    ])
    func testPressNeedsOwnSideBit(code: Int, own: UInt64, other: UInt64) {
        let k = UInt16(code)
        #expect(BlockPolicy.isKeyPress(.flagsChanged, keyCode: k, flags: CGEventFlags(rawValue: own)))
        #expect(!BlockPolicy.isKeyPress(.flagsChanged, keyCode: k, flags: CGEventFlags(rawValue: other)))
        #expect(!BlockPolicy.isKeyPress(.flagsChanged, keyCode: k, flags: []))
    }

    @Test func testUnknownFlagsChangedKeyIsNotAPress() {
        #expect(!BlockPolicy.isKeyPress(.flagsChanged, keyCode: UInt16(kVK_ANSI_A), flags: CGEventFlags(rawValue: ~0)))
    }

    @Test func testCapsLockCountsEitherWay() {
        #expect(BlockPolicy.isKeyPress(.flagsChanged, keyCode: UInt16(kVK_CapsLock), flags: .maskAlphaShift))
    }
}
