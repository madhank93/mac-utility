#!/usr/bin/env bash
# Installs Casks/macutility.rb from a local zip through a throwaway tap, without publishing.
# Usage: scripts/test-cask.sh [path/to/MacUtility-<version>.zip]   (default: fresh dev build)
# Remove afterwards: brew uninstall --zap --cask local/macutility-test/macutility && brew untap local/macutility-test
set -euo pipefail

cd "$(dirname "$0")/.."
tap=local/macutility-test

zip="${1:-}"
if [[ -z "$zip" ]]; then
    scripts/build-app.sh >/dev/null
    zip=build/MacUtility-dev.zip
    rm -f "$zip"
    ditto -c -k --keepParent build/MacUtility.app "$zip"
fi
zip="$(cd "$(dirname "$zip")" && pwd)/$(basename "$zip")"
sha="$(shasum -a 256 "$zip" | awk '{print $1}')"

brew tap "$tap" >/dev/null 2>&1 || brew tap-new --no-git "$tap" >/dev/null
casks="$(brew --repo "$tap")/Casks"
mkdir -p "$casks"
sed -e "s|^  url \".*\"|  url \"file://$zip\"|" -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" \
    Casks/macutility.rb > "$casks/macutility.rb"

HOMEBREW_NO_INSTALL_CLEANUP=1 brew reinstall --cask "$tap/macutility"
