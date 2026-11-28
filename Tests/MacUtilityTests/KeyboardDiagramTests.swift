import Carbon.HIToolbox
import Testing
@testable import MacUtility

struct KeyboardDiagramTests {
    @Test(arguments: [(kKeyboardANSI, kVK_ANSI_Grave), (kKeyboardISO, kVK_ISO_Section), (kKeyboardJIS, kVK_JIS_Yen)])
    func testLayoutKeysAreUniqueAndComplete(layout: Int, specific: Int) {
        // ISO return spans two rows, so it's drawn twice on purpose.
        let codes = KeyboardDiagram.countedKeys(for: layout).map(\.code).filter { $0 != kVK_Return }
        #expect(Set(codes).count == codes.count, "duplicate keycode in layout \(layout)")
        #expect(codes.contains(kVK_Space))
        #expect(KeyboardDiagram.countedKeys(for: layout).contains { $0.code == kVK_Return })
        #expect(codes.contains(specific))
    }
}
