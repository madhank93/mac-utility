# Mac Utility — Plan

A single macOS app that hosts a growing set of small utilities.

1. **Keyboard Clean** — lock keyboard / trackpad / mouse while wiping them. *(building first)*
2. **iPhone Remote** — use an iPhone as keyboard + trackpad for the Mac. *(later)*

Mockups: https://claude.ai/artifact/8zhjVSm6Cdh9bErdrvYjNr (private until shared). v2 row = main window in single-column
layout (title, big Start pill, launch card, Options card with What to lock / Screen / Unlocking tabs) + concepts:
relay clean, notch island, grime map.

---

## 1. Stack

**Swift + SwiftUI, AppKit where needed. macOS 14+.**

Every hard part is a native API: `CGEventTap`, `NSWindow` levels, `SMAppService`,
`MenuBarExtra`, TCC permission prompts. The app is Mac-only by nature, so a
cross-platform shell buys nothing.

### Why not Wails (Go + web UI)

| Pros | Cons for this app |
|---|---|
| Web UI skills reuse, typed TS bindings | Core still needs cgo + Objective-C → four languages |
| ~10–15 MB vs Electron's 150 MB+ | Event-tap callback crossing into Go risks GC pauses → tap timeout → keyboard silently unlocks |
| Cross-platform | Lock logic is OS-specific; nothing shared but UI |
| Go: simple, fast builds | v2 single-window; overlay must cover every display. Tray support weak in v2 |
| | Non-native look; universal binary + notarization with cgo is extra work |

Wails suits a web app with a few native calls. This is a native app with a small UI.

---

## 2. Distribution constraints

- An active (blocking) event tap needs the **Accessibility** permission and is not
  allowed in the App Sandbox → **no Mac App Store**. Ship as Developer ID,
  notarized, DMG + Homebrew cask, Sparkle for updates.
- The TCC grant is tied to the code signature. Sign dev builds with a stable
  identity or the permission is lost on every rebuild.
- Needs a paid Apple Developer account for notarization.

---

## 3. App shell

- **Toolbox window**: `NavigationSplitView`, sidebar = tools, detail = tool panel.
- **Menu bar** `MenuBarExtra` with one quick-action row per tool.
- Setting: show in Dock / menu bar / both (Dock click to clean is a real workflow).
- One permission onboarding flow shared by all tools.

```
MacUtility/
├── App/            MacUtilityApp.swift, Permissions.swift, Onboarding
├── Shared/Input/   event tap + event post helpers (shared by tools 1 and 2)
└── Tools/
    └── KeyboardClean/
        InputBlocker.swift   tap lifecycle, timeout re-enable, block filter
        LockOverlay.swift    NSPanel per screen, .screenSaver level, all Spaces
        LockView.swift       SwiftUI overlay content (concepts A/B/C)
        Settings.swift       @AppStorage
```

No plugin protocol until tool #2 exists. The block/allow decision is a pure
function (`CGEventType`, flags, settings → Bool) so it is unit-testable.

---

## 4. Keyboard Clean — design

### Main panel
- Icon, title, one-line description.
- **Start Cleaning** primary button with hotkey chip (⌃⌥⌘K).
- Helper line under the button reflects current settings (countdown, unlock method).
- **Presets**: Keyboard only · Everything · Screen.
- Option groups: **What to lock**, **Screen**, **Unlocking**, **Start**.
- Privacy line: no keystrokes stored or sent.

### Overlay concepts
| | Concept | Use |
|---|---|---|
| A | **Coverage map** (default): dimmed screen, keyboard diagram, keys light up as wiped, % touched, countdown, hold-to-unlock ring | Keyboard cleaning; the differentiator |
| B | **Screen clean**: pure black (dust) or white (smudges), hint fades after 2 s | Cleaning the display |
| C | **HUD pill**: small top pill, screen stays visible | Clean while watching something |

- Keyboard diagram follows physical layout (ANSI / ISO / JIS via `KBGetLayoutType`).
- Hold-to-unlock: progress ring + haptic tick per second; release cancels.
- All keys wiped → "All keys wiped ✓", no auto-unlock.

### Entry points
Global hotkey · menu bar · Dock click with "start on launch" · `macutility://clean` URL.
Shortcuts uses the URL via "Open URLs"; a native App Intents action needs an
Xcode build (SwiftPM doesn't emit the intents metadata) — revisit with Phase 6 packaging.

---

## 5. Edge cases

### Input (I)
| # | Case | Handling |
|---|---|---|
| I1 | External / Bluetooth / Magic keyboards | HID-level tap covers all; test each |
| I2 | Media, brightness, backlight keys | Block `NSSystemDefined` (type 14). Test F3/F4/F5/F6 on Apple silicon individually |
| I3 | Caps Lock | LED/state may toggle in hardware. Save at lock, restore at unlock (`IOHIDSetModifierLockState`) |
| I4 | fn / Globe | Block `flagsChanged`; verify emoji picker / dictation does not open |
| I5 | Trackpad gestures | Block gesture, magnify, swipe, rotate, pressure event types; test Spaces swipe, Mission Control, Notification Center edge swipe, force click |
| I6 | Cursor movement | Drop move/drag events; hold-to-unlock is position-independent |
| I7 | Wacom / tablet | Block tablet event types under "mouse" |
| I8 | Touch Bar (Intel) | Private API — skipped for v1 |
| I9 | Power button, Touch ID, lid | Cannot block. Warn on overlay; see S1 |
| I10 | Voice Control / Switch Control / Keyboard Viewer | Let every process-injected event through (pid ≠ 0), remote-control tools included: they are not physical contact, and they are a way back in |
| I11 | Apps reading HID directly (games via GCKeyboard, Steam, Karabiner, remote-desktop tools) | Event tap can't stop them. Detect known bundle IDs running; warn on main window |
| I12 | Cloth presses many keys at once (rollover) | Coverage map counts each keycode; no assumptions about one-key-at-a-time |
| I13 | Keyboard layout switch hotkey (⌃Space, fn) | Blocked like any key; restore input source at unlock if it changed |

### Modifier and click state (M)
| # | Case | Handling |
|---|---|---|
| M1 | Lock starts with ⌘ (or hotkey modifiers) held | Countdown; let key-ups through for keys down at lock time; post a clear-flags `flagsChanged` on unlock |
| M2 | Lock starts with mouse button down | Let the matching mouse-up through |
| M3 | Unlock gesture's own mouse-up | Swallow it so it does not click the app underneath; same for a button held when auto-unlock fires |
| M4 | Key held through unlock | App gets key-up without key-down; harmless |
| M5 | Accidental unlock while wiping trackpad | 3 s hold is rare when wiping; offer 5 s / 10 s |

### System state (S)
| # | Case | Handling |
|---|---|---|
| S1 | Sleep, lid close, power press, screen lock | **End cleaning mode.** At the lock screen the tap does not apply — wiping would type into the password field |
| S2 | Display sleep during long clean | `IOPMAssertion` (prevent idle display sleep) while locked |
| S3 | Secure input on (password field, Terminal Secure Keyboard Entry) | Tap does not see keys. Check `IsSecureEventInputEnabled()` before start; warn and name the app. Keyboard locks only — pointer-only locks ignore it |
| S4 | Fast user switching | End cleaning mode |
| S5 | Display connected/removed mid-lock | Observe `didChangeScreenParametersNotification`; add/remove overlays |
| S6 | Full-screen apps, Spaces, Stage Manager | `.screenSaver` level, `.canJoinAllSpaces` + `.fullScreenAuxiliary` |
| S7 | Notch | Lay out within `safeAreaInsets` |
| S8 | Notifications | Above screenSaver level is fine; Focus toggle skipped for v1 |
| S9 | Relay clean: device that unlocks is the one not being wiped | Keyboard step → trackpad click advances; trackpad step → Space advances; screen step locks both, hold-click or timer ends it |
| S10 | Notch island on a display without a notch / clamshell mode | No notch island in v1: floating pill on every display |
| S11 | Mirrored displays / Sidecar / AirPlay display | One overlay per `NSScreen`; mirrored sets report one screen — test both |

### Failsafe (F) — user must never be stuck
| # | Case | Handling |
|---|---|---|
| F1 | App crash | Tap dies with process → input restored |
| F2 | Main thread hang | Tap on its own thread/run loop; OS times out a stalled tap anyway |
| F3 | `kCGEventTapDisabledByTimeout` / `ByUserInput` | Re-enable immediately; if it fails, end lock and drop overlay. Next mouse-down clears any pending mouse-up state (release lost while disabled) |
| F4 | Accessibility revoked mid-lock | Tap invalidates → tear down |
| F5 | Hold-to-unlock impossible (broken button) | Auto-unlock is mandatory when trackpad is locked; no "never" option. Stored hold/auto-unlock values capped at 10 s / 300 s |
| F6 | Last resort | Power button (hold to force restart); documented |

### Permissions and install (P)
| # | Case | Handling |
|---|---|---|
| P1 | First run | Onboarding sheet, open the Accessibility pane, poll until granted |
| P2 | Stale TCC entry after re-sign | Detect "trusted but tap creation fails"; tell user to remove and re-add |
| P3 | Running from DMG / Downloads (translocation) | Offer "Move to Applications" |
| P4 | Dev rebuilds | Stable signing identity |

### Privacy and trust (T)
| # | Case | Handling |
|---|---|---|
| T1 | App is technically keylogger-capable | Only keycode positions, in memory, for the coverage map. No logs, no network. State it in app and README |
| T3 | Grime map (opt-in key counts) | Off by default. Per-key counts only, no order/app/time. Needs Input Monitoring (listen-only tap, separate TCC grant). Reset on every clean |
| T2 | Updates | Sparkle with EdDSA-signed appcast over HTTPS |

---

## 6. Planning ahead for iPhone Remote

| Concern | Decision now |
|---|---|
| Permission | Same Accessibility grant (inject via `CGEventPost`); one onboarding flow |
| Event code | Tap + post helpers live in `Shared/Input/` |
| Remote input while cleaning | Tag injected events via `kCGEventSourceUserData`; Keyboard Clean blocks them by default but accepts a remote "unlock" command (extra failsafe) |
| Background | Menu bar agent already runs without a window |
| Repo | Later: `RemoteIOS/` target + `Packages/RemoteProtocol/` shared Swift package |

Known constraints for later:
- iPhone cannot act as a Bluetooth HID device (no public API) → network only:
  Network.framework + Bonjour.
- Pairing code shown on Mac + TLS; otherwise anyone on the LAN could type into the Mac.
- Text via `CGEventKeyboardSetUnicodeString` (layout-independent); shortcuts as keycode + flags.
- Trackpad: relative moves; continuous scroll with scroll phases for momentum.
- System multi-finger gestures cannot be synthesized publicly → map to shortcuts (⌃↑, ⌃←/→).
- iOS needs Local Network permission.

---

## 7. Phases (Keyboard Clean)

| # | Deliverable | Done when |
|---|---|---|
| 0 | Xcode project, shell (sidebar window + menu bar), signing | Signed build runs, Dock/menu bar setting works |
| 1 | `InputBlocker`: I1–I7, M1–M4, F3 | All key classes blocked; timeout re-enable verified |
| 2 | Overlay A on all screens + hold-to-unlock ring (S5–S7) | Covers all displays, Spaces, full-screen apps |
| 3 | Safety: S1–S4, F2–F5 | Sleep/lock ends mode; secure-input warning shown |
| 4 | Onboarding P1–P3, presets, countdown, auto-unlock | Fresh install → working lock with no terminal |
| 5 | Overlays B and C, hotkey, Shortcuts action, URL scheme | Feature-complete |
| 6 | Manual test matrix (all rows above), notarized release, cask | `brew install --cask` works |

Skipped for v1: Touch Bar (I8), Focus/DND toggle (S8), Sparkle updates (T2; the cask covers updates), grime map (T3).

### Manual test matrix
Every key row · fn/Globe · media keys · Mission Control/Launchpad keys · ⌘Tab ·
⌘Space · ⌃⌘Q · ⌘⌥Esc · built-in + external keyboard · Magic Mouse + trackpad
gestures · two monitors · full-screen app frontmost · sleep/wake while locked ·
secure input active.
