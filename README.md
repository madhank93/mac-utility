# Mac Utility

A macOS app that hosts a set of small utilities. The first tool is **Keyboard Clean**:
it locks the keyboard and trackpad/mouse so you can wipe them without typing or clicking.

Keystrokes are never stored or sent. During a session the app keeps only which keys were
wiped, in memory, to draw the coverage map.

## Requirements

- macOS 14 or later
- Swift 6 toolchain (Xcode or Command Line Tools)
- Accessibility permission (the input lock uses an event tap)

## Install

No release is published yet; until then, build from source below.

Homebrew (the repo is not named `homebrew-*`, so the tap needs its URL):

```bash
brew tap madhank93/mac-utility https://github.com/madhank93/mac-utility
brew install --cask macutility
```

Manual: download `MacUtility-<version>.zip` from the GitHub Releases page, unzip it, drag
`MacUtility.app` to `/Applications` and open it.

Release builds are notarized. macOS blocks a dev or ad-hoc build copied to another Mac, and
on macOS 15+ right-click > Open no longer bypasses that. Open it once, then go to System
Settings > Privacy & Security and click Open Anyway, or run
`xattr -dr com.apple.quarantine /Applications/MacUtility.app`.

Uninstall, then remove the Accessibility entry:

```bash
brew uninstall --zap --cask macutility
tccutil reset Accessibility com.madhan.macutility
```

## Build and run

```bash
scripts/build-app.sh
open build/MacUtility.app
```

The script builds the SwiftPM release product, wraps it in `build/MacUtility.app`, and
signs it. It signs with `SIGN_IDENTITY` if set, otherwise the first "Apple Development"
identity in your keychain, otherwise ad-hoc. Ad-hoc builds lose the Accessibility grant on
every rebuild. Optional env: `SWIFT_BUILD_FLAGS`, `CODESIGN_FLAGS`.

## Accessibility permission

On first run the panel shows an onboarding card. Click **Open Accessibility Settings**,
enable Mac Utility under System Settings > Privacy & Security > Accessibility, and the panel
updates on its own. If the app is not in `/Applications` (or runs translocated), it asks
you to move it first so the grant sticks.

The grant is tied to the code signature. After switching signing identity (for example from
an Apple Development build to a Developer ID release), reset it and grant again:

```bash
tccutil reset Accessibility com.madhan.macutility
```

If the lock fails to start with a "Re-grant Accessibility" message, remove the app from the
Accessibility list and add it back.

## Using Keyboard Clean

### What to lock

| Preset | Locks | Screen |
|---|---|---|
| Keyboard only | keyboard | dim with key map |
| Everything | keyboard, trackpad and mouse | dim with key map |
| Screen | keyboard, trackpad and mouse | black |
| Relay | steps through devices (below) | dim, then black |

The **What to lock** tab has the same toggles. Blocked input includes media, brightness and
backlight keys, fn/Globe, gestures, scrolling and tablet events. Events injected by other
processes (Voice Control, Switch Control, Keyboard Viewer) pass through, and so does input from
remote-control tools such as Screen Sharing: the lock guards against a cloth on the keys, not a
remote user, and a remote session stays a way back in if the local failsafes fail.

**Relay** cleans one device at a time; only the action that advances gets through:

1. Wipe the keyboard. Click to continue.
2. Wipe the trackpad. Press Space to continue.
3. Wipe the screen (black). Hold click to unlock.

Steps 1 and 2 cannot be ended by hold-to-unlock; only advancing or the auto-unlock timer.

### Screen

- **Dim with key map**: dimmed screen with a keyboard diagram (ANSI, ISO or JIS, matching
  your hardware) that lights up keys as they are wiped, a percent-wiped figure, the
  auto-unlock countdown and the unlock ring. Reaching 100% shows "All keys wiped" but does
  not unlock.
- **Black** / **White**: solid fill for cleaning the display; the hint fades after 2 s.
- **Small pill**: a small pill below the menu bar/notch; the screen stays visible.

Every connected display is covered, including full-screen apps and all Spaces.

### Start

A countdown (0, 3 or 5 s) runs before the lock engages. Optionally, clicking the Dock icon
starts a session.

### Unlocking

- **Hold to unlock**: hold the trackpad/mouse button for 3, 5 or 10 s. A ring fills with a
  haptic tick each second; releasing cancels.
- **Auto-unlock**: ends the session after 1, 2 or 5 min. It can be turned off only when the
  pointer is not locked, so a broken button can never leave you stuck.
- The session also ends on system sleep, display sleep, screen lock and fast user switching,
  since the lock screen is outside the tap and wiping would type into the password field.
- If the event tap is disabled and cannot be re-enabled, the session ends and input is
  restored. Quitting or crashing the app also restores input.
- The power button and Touch ID are never blocked.

A session will not start while secure keyboard entry is on (a focused password field, or
Terminal's Secure Keyboard Entry); the panel names the app responsible. The panel also warns
when Karabiner or Steam is running, since they read the keyboard directly.

### Entry points

- **Start Cleaning** button in the main window
- Global hotkey **Control-Option-Command-K** (hidden in the panel if another app owns it)
- Menu bar item > Start Cleaning
- URL `macutility://clean`
- Shortcuts: an "Open URLs" action with `macutility://clean`
- Dock click, if enabled under Start

The sidebar's **Show in** setting puts the app in the Dock, the menu bar, or both.

## Tests

```bash
swift test
```

## Release

```bash
xcrun notarytool store-credentials <profile>   # once
SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=<profile> scripts/release.sh
```

`scripts/release.sh` builds a universal (arm64 + x86_64) app with hardened runtime, signs it
with the Developer ID identity, notarizes and staples it, and writes
`build/MacUtility-<version>.zip` along with its SHA-256. Re-grant Accessibility once after
switching to a Developer ID build (see above).

To try the cask before publishing, run `scripts/test-cask.sh build/MacUtility-<version>.zip`.
It installs from the local zip through a throwaway `local/macutility-test` tap. With no
argument, it builds and installs a dev zip.

Then publish the zip and commit the version and SHA-256 that `release.sh` wrote to the cask:

```bash
gh release create v<version> build/MacUtility-<version>.zip
git commit -m "Release <version>" Casks/macutility.rb
```
