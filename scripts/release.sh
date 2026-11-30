#!/usr/bin/env bash
# Builds a universal, Developer ID-signed, notarized and stapled build/MacUtility-<version>.zip.
# Usage: SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=<profile> scripts/release.sh
# NOTARY_PROFILE is a keychain profile from `xcrun notarytool store-credentials`.
# A Developer ID build has a different designated requirement than Apple Development builds,
# so re-grant Accessibility once after switching: tccutil reset Accessibility com.madhan.macutility
set -euo pipefail

cd "$(dirname "$0")/.."
die() { echo "error: $*" >&2; exit 1; }

[[ "${SIGN_IDENTITY:-}" == "Developer ID Application: "* ]] ||
    die 'SIGN_IDENTITY must be set to a "Developer ID Application: …" identity.'
[[ -n "${NOTARY_PROFILE:-}" ]] ||
    die 'NOTARY_PROFILE must name a `xcrun notarytool store-credentials` keychain profile.'
security find-identity -v -p codesigning | grep -F "\"$SIGN_IDENTITY\"" >/dev/null ||
    die "identity not in keychain: $SIGN_IDENTITY (see: security find-identity -v -p codesigning)"

# Event taps and Accessibility need no entitlements; hardened runtime alone is enough.
SWIFT_BUILD_FLAGS="--arch arm64 --arch x86_64" \
CODESIGN_FLAGS="--options runtime --timestamp" \
    scripts/build-app.sh

app=build/MacUtility.app
lipo "$app/Contents/MacOS/MacUtility" -verify_arch arm64 x86_64 || die "binary is not universal"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
zip="build/MacUtility-$version.zip"

rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"

codesign --verify --strict --verbose=2 "$app"
spctl -a -t exec -vv "$app"
sha="$(shasum -a 256 "$zip" | awk '{print $1}')"
sed -i '' -e "s/^  version \".*\"/  version \"$version\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" Casks/macutility.rb
echo "$zip  sha256 $sha (written to Casks/macutility.rb)"
