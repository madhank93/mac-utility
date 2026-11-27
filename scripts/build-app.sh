#!/usr/bin/env bash
# Builds and signs build/MacUtility.app from the SwiftPM release product.
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release
bin="$(swift build -c release --show-bin-path)/MacUtility"

app=build/MacUtility.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/MacUtility"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.madhan.macutility</string>
    <key>CFBundleName</key><string>MacUtility</string>
    <key>CFBundleExecutable</key><string>MacUtility</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>LSUIElement</key><false/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>com.madhan.macutility</string>
            <key>CFBundleURLSchemes</key><array><string>macutility</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# The Accessibility grant is bound to the signature; a stable identity keeps it across rebuilds (P4).
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identity="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')"
fi
if [[ -z "$identity" ]]; then
    identity="-"
    echo "warning: no Apple Development identity found; ad-hoc signing. The Accessibility grant will be lost on every rebuild." >&2
fi
codesign --force --sign "$identity" "$app"

echo "$PWD/$app"
