# Keyboard Clean: release test checklist

Run on real hardware before each release. IDs refer to PLAN.md §5. `[HW: …]` = needs that hardware.

## Setup
- Build: `scripts/build-app.sh && open build/MacUtility.app` (move to `/Applications` for a stable grant).
- Grant Accessibility (onboarding card > **Open Accessibility Settings**); panel updates on its own.
- Escape hatch: keep an SSH session open and run `killall MacUtility` (quit restores input); otherwise wait for auto-unlock (default 2 min) or use the power button.

Defaults: hold to unlock 3 s, auto-unlock 2 min, countdown 3 s.

## Keyboard keys
- [ ] I1 — lock, press every key row on the built-in keyboard → nothing typed; each key lights in the diagram
- [ ] I1 — repeat on an external USB/Bluetooth keyboard → same `[HW: external keyboard]`
- [ ] I12 — press a palm-full of keys at once → all counted; percent rises accordingly
- [ ] I3 — toggle Caps Lock while locked → after unlock, Caps Lock state matches pre-lock
- [ ] I4 — press fn/Globe alone, fn+E, double-fn → no emoji picker, no dictation
- [ ] I13 — ⌃Space / fn layout switch while locked → no change; input source same after unlock
- [ ] Wipe every key → "All keys wiped ✓" shown; session does not unlock
- [ ] ISO — press § (top-left) and the key left of Z → each lights its own physical key in the diagram, not the other `[HW: ISO keyboard]` (mapping unverified)
- [ ] JIS — press ¥, _, 英数, かな → each lights its key; no grave key drawn `[HW: JIS keyboard]`

## System keys and shortcuts
- [ ] I2 — F3 (Mission Control), F4 (Launchpad/Spotlight), F5, F6 individually → no action
- [ ] I2 — brightness, keyboard backlight, volume, play/pause → no change
- [ ] ⌘Tab → no app switch
- [ ] ⌘Space → Spotlight does not open
- [ ] ⌃⌘Q → screen does not lock
- [ ] ⌘⌥Esc → Force Quit window does not open
- [ ] M1 — start via hotkey with ⌃⌥⌘ still held → no stuck modifiers after unlock (type a letter in a text field)
- [ ] M4 — hold a key through unlock → no repeat/stuck key afterwards
- [ ] I9 — overlay shows "Power button and Touch ID still work"; Touch ID still responds

## Pointer and trackpad (Everything preset)
- [ ] I6 — move cursor, drag → cursor does not move/drag; hold-to-unlock works wherever the cursor is
- [ ] I5 — 3/4-finger swipe between Spaces, Mission Control swipe, Notification Center edge swipe → none trigger
- [ ] I5 — pinch, rotate, force click, two-finger scroll → none reach apps
- [ ] I5 — Magic Mouse swipe and scroll → blocked `[HW: Magic Mouse]`
- [ ] I7 — tablet pen move/tap → blocked `[HW: Wacom]`
- [ ] M2 — start with mouse button held → release is delivered; no stuck drag
- [ ] M2 — start with right button held (and a middle button) → release delivered; no stuck context menu `[HW: 3-button mouse]`
- [ ] M3 — complete hold-to-unlock over a button in another app → that button is not clicked
- [ ] M3 — Hold 10 s, pointer locked: press and keep holding over another app's button ~5 s before auto-unlock → session ends; releasing does not click it
- [ ] Hold 3 / 5 / 10 s (Unlocking tab) → ring fills with a haptic tick each second; releasing early cancels
- [ ] M5 — wipe trackpad normally on 3 s setting → no accidental unlock

## Displays, Spaces, full-screen
- [ ] S6 — full-screen app frontmost, start → overlay covers it
- [ ] S6 — switch Spaces before lock / Stage Manager on → overlay on current Space, no gaps
- [ ] Two monitors → overlay on every display `[HW: external display]`
- [ ] S5 — connect/disconnect a display mid-lock → overlay added/removed `[HW: external display]`
- [ ] S11 — mirrored displays; Sidecar/AirPlay display → covered `[HW: external display / iPad]`
- [ ] S7 — notch Mac, Small pill → pill sits below the notch/menu bar, not under it
- [ ] S10 — clamshell or non-notch display, Small pill → pill shown on every display, below its menu bar `[HW: external display]`

## Safety: sleep, lock, secure input
- [ ] S1 — close lid / Apple menu > Sleep while locked → on wake, session ended, input works
- [ ] S1 — screen lock while locked (power press) → session ended; typing at lock screen goes to password field normally after
- [ ] S2 — leave locked for full auto-unlock with short display-sleep setting → display stays on
- [ ] S4 — fast user switch while locked → session ended
- [ ] S3 — focus a password field (e.g. Safari) then Start → refused; message names the app
- [ ] S3 — Terminal > Secure Keyboard Entry on, then Start → refused; names Terminal
- [ ] S3 — Start, then focus a password field during the countdown → lock refused when countdown ends
- [ ] S3 — trigger a refusal via ⌃⌥⌘K with the main window closed → alert shows the reason
- [ ] S3 — same refusal with the main window open but behind another app → alert shows
- [ ] S3 — pointer-only lock with Terminal Secure Keyboard Entry on → lock starts, pointer blocked, session not ended by the 1 s check
- [ ] S3 — Keyboard only, mid-lock click into a password field → session ends within 1 s with alert
- [ ] I11 — Karabiner, Steam, BetterTouchTool, Keyboard Maestro, Hammerspoon, TeamViewer or AnyDesk running → panel warns; quitting it clears the warning live
- [ ] I10 — Voice Control / Keyboard Viewer input during lock → passes through
- [ ] I10 — Screen Sharing from another Mac during lock → remote keys and clicks pass through

## Watchdog and timeout
- [ ] Auto-unlock 1 / 2 / 5 min → overlay countdown "Unlocks in m:ss"; session ends at 0
- [ ] F5 — with trackpad locked, Auto-unlock picker has no Off; caption "Off is unavailable while the trackpad is locked."
- [ ] F5 — Keyboard only preset → Off available and works
- [ ] F3 — heavy load / long lock (e.g. `yes > /dev/null` ×N) → tap stays enabled, or session ends and input returns
- [ ] F2 — `kill -STOP` the app over SSH while locked → input returns within auto-unlock + 15 s; holding the button > hold + 2 s also frees input
- [ ] F1 — `kill -9` the app over SSH while locked → input returns immediately

## Permission revoke
- [ ] F4 — revoke Accessibility mid-lock (via SSH `tccutil reset Accessibility com.madhan.macutility`) → input restored, overlay drops
- [ ] P1 — fresh install → onboarding card, grant, panel updates without relaunch
- [ ] P2 — re-sign with another identity, Start → "…Re-grant Accessibility: remove Mac Utility from the list, then add it again."
- [ ] P2 — revoke Accessibility (not trusted), Start via hotkey → "needs Accessibility permission" message
- [ ] P3 — run from Downloads/DMG → "Move Mac Utility to Applications first…" + **Show in Finder**

## Relay mode (S9)
- [ ] Step 1 "Wipe the keyboard · Click to continue" → keys blocked, trackpad free; click advances
- [ ] Step 1 — holding click does not unlock
- [ ] Step 2 "Wipe the trackpad · Press Space to continue" → pointer blocked; Space advances; long press on trackpad does not unlock or trip watchdog
- [ ] Step 3 "Wipe the screen" (black) → both blocked; hold click unlocks
- [ ] Leave any step idle → auto-unlock timer ends the session

## Overlays B/C (Screen tab)
- [ ] Dim with key map → diagram matches hardware layout (ANSI/ISO/JIS), percent, countdown, ring
- [ ] Plug in an ISO/JIS keyboard after launch, type on it, lock → diagram follows the new layout
- [ ] Black / White → solid fill; hint fades after 2 s; ring appears while holding
- [ ] Small pill → "Cleaning · m:ss"; screen visible; ring in pill while holding
- [ ] Countdown 0 / 3 / 5 s → "Locking in n…" then lock; 0 locks immediately
- [ ] Countdown **Cancel** in Dim / Black / White / Pill → one click cancels; no lock engages
- [ ] Black / White hint includes "Power button and Touch ID still work"
- [ ] M3 — Keyboard only + Small pill: hold-to-unlock over a Finder icon → after unlock, no stuck drag

## Privacy and last resort
- [ ] T1 — during a lock, `nettop -p MacUtility` shows no connections; no files written under `~/Library` besides the prefs plist
- [ ] F6 — locked with Everything preset, power button still sleeps/shuts down the Mac

## Entry points
- [ ] **Start Cleaning** button in main window
- [ ] ⌃⌥⌘K from another app (hotkey hint hidden if another app owns it)
- [ ] Menu bar item > Start Cleaning
- [ ] `open macutility://clean`
- [ ] Unlock, then `open macutility://clean` within 10 s → ignored; after 10 s → locks
- [ ] `open macutility://clean` refused (secure input on), clear it, retry at once → locks (no cooldown)
- [ ] Shortcuts "Open URLs" with `macutility://clean`
- [ ] Dock click with "Start cleaning when the Dock icon is clicked" on; off → just opens window
- [ ] Show in Dock / Menu bar / Both → app appears where set
