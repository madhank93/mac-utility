import Foundation
import Testing
@testable import MacUtility

struct LockOptionsTests {
    @Test(arguments: [
        // (pointer, relay, autoUnlock in, autoUnlock out)
        (false, false, nil, nil), (true, false, nil, 120), (false, true, nil, 120),
        (true, false, 30, 30), (false, true, 30, 30), (false, false, 30, 30),
    ] as [(Bool, Bool, Double?, Double?)])
    func testEnforceAutoUnlock(pointer: Bool, relay: Bool, input: Double?, expected: Double?) {
        var o = LockOptions()
        o.pointer = pointer
        o.relayStep = relay ? .trackpad : nil
        o.autoUnlockSeconds = input
        o.enforceAutoUnlock()
        #expect(o.autoUnlockSeconds == expected)
    }

    @Test(arguments: [
        // (hold in, auto in, hold out, auto out)
        (3, 120, 3, 120), (1e9, 1e9, 10, 300), (0, .infinity, 3, 300), (.nan, .nan, 3, 300), (10, 300, 10, 300),
    ] as [(Double, Double, Double, Double)])
    func testEnforceCapsExternalValues(hold: Double, auto: Double, holdOut: Double, autoOut: Double) {
        var o = LockOptions()
        o.holdToUnlockSeconds = hold
        o.autoUnlockSeconds = auto
        o.enforceAutoUnlock()
        #expect(o.holdToUnlockSeconds == holdOut && o.autoUnlockSeconds == autoOut)
    }

    @Test func testRelayChain() {
        #expect(RelayStep.keyboard.next == .trackpad)
        #expect(RelayStep.trackpad.next == .screen)
        #expect(RelayStep.screen.next == nil)
    }

    @Test func testEnterOverridesUserChoices() {
        var o = LockOptions()
        o.keyboard = false
        o.pointer = true
        o.display = .pill
        o.enter(.keyboard)
        #expect(o.keyboard && !o.pointer && o.display == .dim && o.relayStep == .keyboard)
        o.enter(.screen)
        #expect(o.keyboard && o.pointer && o.display == .black && o.relayStep == .screen)
    }

    private func withDefaults(_ values: [String: Any], _ body: (UserDefaults) -> Void) {
        let name = "LockOptionsTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        values.forEach { d.set($1, forKey: $0) }
        body(d)
    }

    @Test func testFromEmptyDefaultsMatchesInit() {
        withDefaults([:]) { #expect(LockOptions.fromDefaults($0) == LockOptions()) }
    }

    @Test func testFromDefaultsReadsEveryKey() {
        typealias K = LockOptions.Keys
        withDefaults([K.keyboard: false, K.pointer: false, K.display: "pill", K.hold: 5.0,
                      K.auto: 0.0, K.countdown: 7]) { d in
            let o = LockOptions.fromDefaults(d)
            #expect(!o.keyboard && !o.pointer && o.display == .pill)
            #expect(o.holdToUnlockSeconds == 5 && o.countdownSeconds == 7)
            #expect(o.autoUnlockSeconds == nil)   // 0 = off, allowed with pointer free
            #expect(o.relayStep == nil)
        }
    }

    @Test func testFromDefaultsForcesAutoUnlockAndHandlesBadDisplay() {
        typealias K = LockOptions.Keys
        withDefaults([K.pointer: true, K.auto: 0.0, K.display: "bogus"]) { d in
            let o = LockOptions.fromDefaults(d)
            #expect(o.autoUnlockSeconds == 120 && o.display == .dim)
        }
    }

    @Test func testFromDefaultsRelayStartsAtKeyboardStep() {
        typealias K = LockOptions.Keys
        withDefaults([K.relay: true, K.pointer: true, K.display: "white", K.auto: 0.0]) { d in
            let o = LockOptions.fromDefaults(d)
            #expect(o.relayStep == .keyboard && o.keyboard && !o.pointer && o.display == .dim)
            #expect(o.autoUnlockSeconds == 120)
        }
    }
}
