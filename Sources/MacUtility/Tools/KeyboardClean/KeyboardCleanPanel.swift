import SwiftUI
import AppKit

struct KeyboardCleanPanel: View {
    static let startOnDockClickKey = "kc.startOnDockClick"

    @ObservedObject private var session = CleaningSession.shared
    @StateObject private var trust = TrustMonitor()

    @AppStorage(LockOptions.Keys.keyboard) private var lockKeyboard = true
    @AppStorage(LockOptions.Keys.pointer) private var lockPointer = true
    @AppStorage(LockOptions.Keys.display) private var display = DisplayMode.dim
    @AppStorage(LockOptions.Keys.hold) private var holdSeconds = 3.0
    @AppStorage(LockOptions.Keys.auto) private var autoUnlockSeconds = 120.0
    @AppStorage(LockOptions.Keys.countdown) private var countdownSeconds = 3
    @AppStorage(LockOptions.Keys.relay) private var relay = false
    @AppStorage(startOnDockClickKey) private var startOnDockClick = false

    private enum Tab: String, CaseIterable { case lock = "What to lock", screen = "Screen", unlocking = "Unlocking", start = "Start" }
    @AppStorage("kc.panelTab") private var tab = Tab.lock

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if trust.isTrusted { startSection } else { onboarding }
                if let error = session.lastError {
                    Text(error).foregroundStyle(.red)
                }
                warnings
                presets
                options
                Text("Keystrokes are never stored or sent. Only which keys were wiped, in memory.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
        }
        .onChange(of: pointerLocks, initial: true) {
            if pointerLocks && autoUnlockSeconds == 0 { autoUnlockSeconds = 120 }   // F5
        }
    }

    private var pointerLocks: Bool { lockPointer || relay }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "keyboard").font(.system(size: 32))
            VStack(alignment: .leading) {
                Text("Keyboard Clean").font(.title2.bold())
                Text("Lock keyboard and trackpad so you can wipe them without typing or clicking.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var startSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { session.start() } label: {
                HStack {
                    Text(startTitle).font(.headline)
                    if AppDelegate.hotKeyRegistered {
                        Text("⌃⌥⌘K").font(.caption.monospaced())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.white.opacity(0.2), in: Capsule())
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 10)
                .foregroundStyle(.white)
                .background(Color.accentColor, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(session.phase != .idle)
            Text(summary).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var startTitle: String {
        switch session.phase {
        case .idle: "Start Cleaning"
        case .countdown(let n): "Starting in \(n)…"
        case .locked: "Cleaning…"
        }
    }

    /// Built from LockOptions so it shows the effective values, including the F5 forced timer.
    private var summary: String {
        let o = LockOptions.fromDefaults()
        let countdown = o.countdownSeconds == 0 ? "no countdown" : "\(o.countdownSeconds) s countdown"
        let auto = o.autoUnlockSeconds.map { "auto-unlock \(Int($0 / 60)) min" } ?? "no auto-unlock"
        return "\(countdown) · hold click \(Int(o.holdToUnlockSeconds)) s to unlock · \(auto)"
    }

    private var onboarding: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Allow Accessibility access").font(.headline)
            Text("macOS only lets apps block keys and clicks with Accessibility access. Enable Mac Utility in System Settings → Privacy & Security → Accessibility; this panel updates on its own.")
                .foregroundStyle(.secondary)
            Button("Open Accessibility Settings") {
                Permissions.prompt()
                Permissions.openAccessibilitySettings()
            }
            if Permissions.shouldMoveToApplications {
                HStack {
                    Text("Quit, drag Mac Utility into Applications, and open it from there, or the permission won't stick.")
                        .font(.callout).foregroundStyle(.orange)
                    Button("Show in Finder") { Permissions.revealInFinder() }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        .onAppear { trust.startPolling() }
        .onDisappear { trust.stopPolling() }
    }

    /// Apps whose own event taps, HID access, or remote input the lock's tap can't stop (I11).
    private static let interferingBundleIDs: Set<String> = [
        "com.valvesoftware.steam",
        "com.hegenberg.BetterTouchTool",
        "com.stairways.keyboardmaestro.engine",
        "org.hammerspoon.Hammerspoon",
        "com.teamviewer.TeamViewer",
        "com.philandro.anydesk",
    ]
    @StateObject private var interfering = InterferingApps()

    private final class InterferingApps: ObservableObject {
        @Published var names: [String] = []

        func refresh() {
            let found = NSWorkspace.shared.runningApplications.compactMap { app -> String? in
                guard let id = app.bundleIdentifier,
                      id.hasPrefix("org.pqrs.") || KeyboardCleanPanel.interferingBundleIDs.contains(id) else { return nil }
                return app.localizedName ?? id
            }
            names = Set(found).sorted()
        }
    }

    @ViewBuilder private var warnings: some View {
        Group {
            if !interfering.names.isEmpty {
                Text("\(interfering.names.joined(separator: ", ")) can read or inject input outside the lock and may still see keys or move the pointer while locked. Quit before cleaning.")
                    .font(.callout).foregroundStyle(.orange)
            }
        }
        .onAppear(perform: interfering.refresh)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in interfering.refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in interfering.refresh() }
    }

    private var presets: some View {
        HStack {
            Button("Keyboard only") { apply(keyboard: true, pointer: false, display: .dim) }
            Button("Everything") { apply(keyboard: true, pointer: true, display: .dim) }
            Button("Screen") { apply(keyboard: true, pointer: true, display: .black) }
            Button("Relay") { apply(keyboard: true, pointer: true, display: .dim, relay: true) }
        }
    }

    private func apply(keyboard: Bool, pointer: Bool, display: DisplayMode, relay: Bool = false) {
        lockKeyboard = keyboard
        lockPointer = pointer
        self.display = display
        self.relay = relay
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Options").font(.headline)
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()

            switch tab {
            case .lock:
                Toggle("Relay: keyboard, then trackpad, then screen", isOn: $relay)
                Toggle("Keyboard", isOn: $lockKeyboard).disabled(relay)
                Toggle("Trackpad & mouse", isOn: $lockPointer).disabled(relay)
            case .screen:
                Picker("Screen", selection: $display) {
                    Text("Dim with key map").tag(DisplayMode.dim)
                    Text("Black").tag(DisplayMode.black)
                    Text("White").tag(DisplayMode.white)
                    Text("Small pill").tag(DisplayMode.pill)
                }
                .pickerStyle(.radioGroup)
            case .unlocking:
                Picker("Hold to unlock", selection: $holdSeconds) {
                    ForEach([3.0, 5.0, 10.0], id: \.self) { Text("\(Int($0)) s").tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Auto-unlock", selection: $autoUnlockSeconds) {
                    // F5: a locked pointer can't hold-click if the button fails, so the timer is mandatory.
                    ForEach(pointerLocks ? [60.0, 120, 300] : [0.0, 60, 120, 300], id: \.self) {
                        Text($0 == 0 ? "Off" : "\(Int($0 / 60)) min").tag($0)
                    }
                }
                .pickerStyle(.segmented)
                if pointerLocks {
                    Text("Off is unavailable while the trackpad is locked.").font(.caption).foregroundStyle(.secondary)
                }
            case .start:
                Picker("Countdown", selection: $countdownSeconds) {
                    ForEach([0, 3, 5], id: \.self) { Text("\($0) s").tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Start cleaning when the Dock icon is clicked", isOn: $startOnDockClick)
            }
        }
        .padding()
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }
}
