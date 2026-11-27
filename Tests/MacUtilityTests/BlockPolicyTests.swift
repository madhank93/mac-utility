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
}
