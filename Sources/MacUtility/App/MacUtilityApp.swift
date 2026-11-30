import SwiftUI
import Carbon.HIToolbox

enum ShowIn: String, CaseIterable, Identifiable {
    case dock, menuBar, both
    static let key = "app.showIn"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dock: "Dock"
        case .menuBar: "Menu bar"
        case .both: "Both"
        }
    }

    static var stored: ShowIn { ShowIn(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .both }

    func applyActivationPolicy() {
        NSApp.setActivationPolicy(self == .menuBar ? .accessory : .regular)
    }
}

@main
struct MacUtilityApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(ShowIn.key) private var showIn = ShowIn.both

    var body: some Scene {
        Window("Mac Utility", id: "main") {
            RootView()
        }
        MenuBarExtra("Mac Utility", systemImage: "keyboard", isInserted: Binding(
            get: { showIn != .dock },
            set: {   // user ⌘-dragged the item out of the menu bar
                guard !$0 else { return }
                showIn = .dock
                ShowIn.dock.applyActivationPolicy()   // RootView's onChange doesn't run when the window is closed
            }
        )) {
            MenuContent()
        }
    }
}

private struct RootView: View {
    @AppStorage(ShowIn.key) private var showIn = ShowIn.both

    var body: some View {
        NavigationSplitView {
            List(selection: .constant("keyboardClean" as String?)) {  // one tool until tool #2 exists
                Label("Keyboard Clean", systemImage: "keyboard").tag("keyboardClean")
            }
            .safeAreaInset(edge: .bottom) {
                Picker("Show in", selection: $showIn) {
                    ForEach(ShowIn.allCases) { Text($0.title).tag($0) }
                }
                .padding()
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            KeyboardCleanPanel()
        }
        .onChange(of: showIn) {
            showIn.applyActivationPolicy()
            NSApp.activate()
        }
    }
}

private struct MenuContent: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Start Cleaning") { CleaningSession.shared.start() }
            .keyboardShortcut("k", modifiers: [.control, .option, .command])
        Button("Open Mac Utility") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Divider()
        Button("Quit") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// false when another app already owns ⌃⌥⌘K; the panel hides the shortcut chip.
    static var hotKeyRegistered = false
    private var hotKey: EventHotKeyRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ShowIn.stored.applyActivationPolicy()
        registerHotKey()
    }

    /// Carbon hotkeys need no Accessibility grant and fire even when the app is in the background.
    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            Task { @MainActor in CleaningSession.shared.start() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4D55_544C), id: 1)  // 'MUTL'
        Self.hotKeyRegistered = installed == noErr
            && RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(controlKey | optionKey | cmdKey),
                                   id, GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme == "macutility" && $0.host == "clean" }) else { return }
        let session = CleaningSession.shared
        // Any app or page can fire this URL, so it must not re-lock right after an unlock.
        if let ended = session.lastEndedAt, -ended.timeIntervalSinceNow < CleaningSession.urlStartCooldown { return }
        session.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard UserDefaults.standard.bool(forKey: KeyboardCleanPanel.startOnDockClickKey) else { return true }
        CleaningSession.shared.start()
        // Still show the window: in Dock-only mode it is the only way back to settings.
        return true
    }
}
