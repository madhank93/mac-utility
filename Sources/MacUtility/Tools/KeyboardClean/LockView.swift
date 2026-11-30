import Carbon.HIToolbox
import SwiftUI

/// Content of one overlay panel; layout depends on `session.options.display`.
struct LockView: View {
    @ObservedObject var session: CleaningSession
    let isPrimaryScreen: Bool

    var body: some View {
        switch session.options.display {
        case .dim: DimView(session: session, isPrimaryScreen: isPrimaryScreen)
        case .black: SolidView(session: session, fill: .black, ink: .white)
        case .white: SolidView(session: session, fill: .white, ink: .black)
        case .pill: PillView(session: session)
        }
    }
}

// MARK: - Concept A: coverage map

private struct DimView: View {
    @ObservedObject var session: CleaningSession
    let isPrimaryScreen: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            if isPrimaryScreen {
                VStack(spacing: 24) {
                    status
                    KeyboardDiagram(touched: session.touchedKeys)
                    UnlockRing(progress: session.holdProgress, size: 44, ink: .white)
                    Text(unlockHint(session)).font(.callout).foregroundStyle(.white.opacity(0.8))
                    Text("Power button and Touch ID still work")
                        .font(.caption).foregroundStyle(.white.opacity(0.5))
                }
                .padding(40)
            }
        }
    }

    @ViewBuilder private var status: some View {
        if case .countdown(let n) = session.phase {
            VStack(spacing: 12) {
                Text("Locking in \(n)…").font(.system(size: 40, weight: .semibold)).foregroundStyle(.white)
                Button("Cancel") { session.end() }
            }
        } else {
            let pct = KeyboardDiagram.coverage(session.touchedKeys)
            VStack(spacing: 6) {
                Text(pct >= 1 ? "All keys wiped ✓" : "\(Int(pct * 100))% wiped")
                    .font(.system(size: 32, weight: .semibold)).foregroundStyle(.white)
                if let remaining = session.remainingSeconds {
                    Text("Unlocks in \(clock(remaining))").font(.callout).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }
}

// MARK: - Concept B: screen clean

private struct SolidView: View {
    @ObservedObject var session: CleaningSession
    let fill: Color
    let ink: Color
    // StateObject, not @State: the Command Line Tools toolchain lacks the SwiftUIMacros plugin @State needs.
    @StateObject private var hint = HintFade()

    var body: some View {
        ZStack {
            fill.ignoresSafeArea()
            VStack(spacing: 16) {
                if case .countdown(let n) = session.phase {
                    Text("Locking in \(n)…").font(.title)
                    Button("Cancel") { session.end() }
                } else {
                    VStack(spacing: 6) {
                        Text(unlockHint(session)).font(.title3)
                        Text("Power button and Touch ID still work").font(.caption).opacity(0.6)
                    }
                    .opacity(hint.visible ? 1 : 0)
                }
                if session.holdProgress > 0 {
                    UnlockRing(progress: session.holdProgress, size: 56, ink: ink)
                }
            }
            .foregroundStyle(ink)
        }
        // Restart the 2 s fade once the lock actually engages, not when the countdown begins.
        .task(id: session.phase == .locked) {
            guard session.phase == .locked else { return }
            hint.visible = true
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeOut(duration: 0.6)) { hint.visible = false }
        }
    }
}

private final class HintFade: ObservableObject {
    @Published var visible = true
}

// MARK: - Concept C: HUD pill

private struct PillView: View {
    @ObservedObject var session: CleaningSession

    var body: some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 13, weight: .medium)).monospacedDigit()
            if case .countdown = session.phase {
                Button("Cancel") { session.end() }.controlSize(.small)
            } else {
                UnlockRing(progress: session.holdProgress, size: 16, ink: .white)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Capsule().fill(.black.opacity(0.8)))
    }

    private var label: String {
        if case .countdown(let n) = session.phase { return "Locking in \(n)…" }
        guard let remaining = session.remainingSeconds else { return "Cleaning" }
        return "Cleaning · \(clock(remaining))"
    }
}

// MARK: - Shared pieces

private struct UnlockRing: View {
    let progress: Double
    let size: CGFloat
    let ink: Color

    var body: some View {
        ZStack {
            Circle().stroke(ink.opacity(0.25), lineWidth: size / 10)
            Circle().trim(from: 0, to: progress)
                .stroke(ink, style: StrokeStyle(lineWidth: size / 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

@MainActor private func unlockHint(_ session: CleaningSession) -> String {
    let s = session.options.holdToUnlockSeconds
    let n = s == s.rounded() ? String(Int(s)) : String(format: "%.1f", s)
    let hold = "Hold click for \(n) s to unlock"
    switch session.options.relayStep {
    case .keyboard?: return "Step 1 of 3 · Wipe the keyboard · Click to continue"
    case .trackpad?: return "Step 2 of 3 · Wipe the trackpad · Press Space to continue"
    case .screen?: return "Step 3 of 3 · Wipe the screen · \(hold)"
    case nil: return hold
    }
}

private func clock(_ seconds: Double) -> String {
    let t = max(0, Int(seconds.rounded(.up)))
    return String(format: "%d:%02d", t / 60, t % 60)
}

// MARK: - Keyboard diagram

/// Mac ANSI / ISO / JIS layout keyed by macOS virtual keycodes, so it matches what the event tap reports.
struct KeyboardDiagram: View {
    let touched: Set<UInt16>

    struct Key { let label: String; let code: Int; var width: Double = 1 }

    static let unit: CGFloat = 40
    static let gap: CGFloat = 4

    private static func k(_ label: String, _ code: Int, _ width: Double = 1) -> Key {
        Key(label: label, code: code, width: width)
    }

    // Rows are annotated separately; one nested literal takes the type checker minutes.
    private static let fnRow: [Key] = [k("esc", kVK_Escape, 2.5), k("F1", kVK_F1), k("F2", kVK_F2), k("F3", kVK_F3),
        k("F4", kVK_F4), k("F5", kVK_F5), k("F6", kVK_F6), k("F7", kVK_F7), k("F8", kVK_F8), k("F9", kVK_F9),
        k("F10", kVK_F10), k("F11", kVK_F11), k("F12", kVK_F12)]
    private static let numberRow: [Key] = [k("`", kVK_ANSI_Grave), k("1", kVK_ANSI_1), k("2", kVK_ANSI_2),
        k("3", kVK_ANSI_3), k("4", kVK_ANSI_4), k("5", kVK_ANSI_5), k("6", kVK_ANSI_6), k("7", kVK_ANSI_7),
        k("8", kVK_ANSI_8), k("9", kVK_ANSI_9), k("0", kVK_ANSI_0), k("-", kVK_ANSI_Minus), k("=", kVK_ANSI_Equal),
        k("delete", kVK_Delete, 1.5)]
    private static let qwertyRow: [Key] = [k("tab", kVK_Tab, 1.5), k("Q", kVK_ANSI_Q), k("W", kVK_ANSI_W),
        k("E", kVK_ANSI_E), k("R", kVK_ANSI_R), k("T", kVK_ANSI_T), k("Y", kVK_ANSI_Y), k("U", kVK_ANSI_U),
        k("I", kVK_ANSI_I), k("O", kVK_ANSI_O), k("P", kVK_ANSI_P), k("[", kVK_ANSI_LeftBracket),
        k("]", kVK_ANSI_RightBracket), k("\\", kVK_ANSI_Backslash)]
    private static let homeRow: [Key] = [k("caps", kVK_CapsLock, 1.75), k("A", kVK_ANSI_A), k("S", kVK_ANSI_S),
        k("D", kVK_ANSI_D), k("F", kVK_ANSI_F), k("G", kVK_ANSI_G), k("H", kVK_ANSI_H), k("J", kVK_ANSI_J),
        k("K", kVK_ANSI_K), k("L", kVK_ANSI_L), k(";", kVK_ANSI_Semicolon), k("'", kVK_ANSI_Quote),
        k("return", kVK_Return, 1.75)]
    private static let shiftRow: [Key] = [k("shift", kVK_Shift, 2.25), k("Z", kVK_ANSI_Z), k("X", kVK_ANSI_X),
        k("C", kVK_ANSI_C), k("V", kVK_ANSI_V), k("B", kVK_ANSI_B), k("N", kVK_ANSI_N), k("M", kVK_ANSI_M),
        k(",", kVK_ANSI_Comma), k(".", kVK_ANSI_Period), k("/", kVK_ANSI_Slash), k("shift", kVK_RightShift, 2.25)]
    private static let modifierRow: [Key] = [k("fn", kVK_Function), k("ctrl", kVK_Control), k("opt", kVK_Option),
        k("cmd", kVK_Command, 1.25), k("", kVK_Space, 5), k("cmd", kVK_RightCommand, 1.25), k("opt", kVK_RightOption)]

    // Read on each access so a keyboard attached after launch gets its own layout.
    static var layout: Int { Int(KBGetLayoutType(Int16(LMGetKbdType()))) }

    static func rows(for layout: Int) -> [[Key]] {
        switch layout {
        case kKeyboardISO:
            let number: [Key] = [k("§", kVK_ISO_Section)] + numberRow.dropFirst()
            let qwerty: [Key] = qwertyRow.dropLast() + [k("return", kVK_Return, 1.5)]
            // Return sits in both rows to draw the tall ISO key; allCodes is a Set so it counts once.
            let home: [Key] = homeRow.dropLast() + [k("\\", kVK_ANSI_Backslash), k("return", kVK_Return, 1.25)]
            let shift: [Key] = [k("shift", kVK_Shift, 1.25), k("`", kVK_ANSI_Grave)] + shiftRow.dropFirst()
            return [fnRow, number, qwerty, home, shift, modifierRow]
        case kKeyboardJIS:
            // JIS Macs have no grave key left of 1, so it's dropped rather than left unreachable.
            // Same ANSI keycodes, JIS caps: = is ^, [ ] are @ [, ' is :, and \ is ] on the home row.
            let number: [Key] = numberRow.dropFirst().dropLast(2)
                + [k("^", kVK_ANSI_Equal), k("¥", kVK_JIS_Yen), k("delete", kVK_Delete, 1.5)]
            let qwerty: [Key] = qwertyRow.dropLast(3)
                + [k("@", kVK_ANSI_LeftBracket), k("[", kVK_ANSI_RightBracket), k("return", kVK_Return, 1.5)]
            let home: [Key] = homeRow.dropLast(2)
                + [k(":", kVK_ANSI_Quote), k("]", kVK_ANSI_Backslash), k("return", kVK_Return, 1.25)]
            let shift: [Key] = shiftRow.dropLast() + [k("_", kVK_JIS_Underscore), k("shift", kVK_RightShift, 1.25)]
            let space: [Key] = [k("英数", kVK_JIS_Eisu), k("", kVK_Space, 3), k("かな", kVK_JIS_Kana)]
            let modifier: [Key] = modifierRow.prefix(4) + space + modifierRow.suffix(2)
            return [fnRow, number, qwerty, home, shift, modifier]
        default:
            return [fnRow, numberRow, qwertyRow, homeRow, shiftRow, modifierRow]
        }
    }

    static var rows: [[Key]] { rows(for: layout) }
    static let arrows = (left: k("◀", kVK_LeftArrow), up: k("▲", kVK_UpArrow),
                         down: k("▼", kVK_DownArrow), right: k("▶", kVK_RightArrow))

    /// Excludes the F-row: on Apple keyboards F1–F12 arrive as media/system events
    /// without kVK_F* keycodes, so they could never count and 100% would be unreachable.
    static func countedKeys(for layout: Int) -> [Key] {
        rows(for: layout).dropFirst().flatMap { $0 } + [k("esc", kVK_Escape), arrows.left, arrows.up, arrows.down, arrows.right]
    }

    static var allCodes: Set<UInt16> { Set(countedKeys(for: layout).map { UInt16($0.code) }) }

    static func coverage(_ touched: Set<UInt16>) -> Double {
        let all = allCodes
        return Double(touched.intersection(all).count) / Double(all.count)
    }

    var body: some View {
        let rows = Self.rows
        return VStack(alignment: .leading, spacing: Self.gap) {
            ForEach(rows.indices, id: \.self) { i in
                HStack(spacing: Self.gap) {
                    ForEach(rows[i].indices, id: \.self) { j in cap(rows[i][j]) }
                    if i == rows.count - 1 { arrowCluster }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.06)))
    }

    private var arrowCluster: some View {
        let a = Self.arrows, half = (Self.unit - Self.gap) / 2
        return HStack(alignment: .bottom, spacing: Self.gap) {
            cap(a.left, height: half)
            VStack(spacing: Self.gap) { cap(a.up, height: half); cap(a.down, height: half) }
            cap(a.right, height: half)
        }
    }

    private func cap(_ key: Key, height: CGFloat = unit) -> some View {
        let lit = touched.contains(UInt16(key.code))
        let width = Self.unit * key.width + Self.gap * (key.width - 1)
        return Text(key.label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(lit ? Color.black : Color.white.opacity(0.7))
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: 6).fill(lit ? Color.accentColor : Color.white.opacity(0.12)))
            .animation(.easeOut(duration: 0.15), value: lit)
    }
}
