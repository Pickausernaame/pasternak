#!/bin/bash
# Builds Pasternak.app into ./build, signs it and installs it into /Applications
# (pass --no-install to skip the install).
# Signs with PASTERNAK_SIGN_IDENTITY if set, else your "Developer ID Application" identity if the
# Keychain has one (security find-identity -v -p codesigning), else ad hoc.
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Pasternak"
APP=build/Pasternak.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Pasternak"
cp "$(dirname "$BIN")/pasternak-cli" "$APP/Contents/MacOS/pasternak-cli"
# Sparkle (updates). Pasternak isn't sandboxed, so Sparkle's XPC services aren't needed.
mkdir -p "$APP/Contents/Frameworks"
ditto "$(dirname "$BIN")/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# One version number: the build number Sparkle compares is the marketing version.
plutil -replace CFBundleVersion -string "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" \
    "$APP/Contents/Info.plist"
cp Resources/MenuBarIcon.svg "$APP/Contents/Resources/"
# Icon Composer icon -> Assets.car (native macOS 26 rendering) + AppIcon.icns fallback for older macOS.
xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 14.0 \
    --output-partial-info-plist "$(mktemp -d)/icon.plist" >/dev/null

IDENTITY="${PASTERNAK_SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
    | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
SIGN=(--force --options runtime --timestamp)
if [ -z "$IDENTITY" ]; then
    IDENTITY=-
    # No hardened runtime ad hoc: its library validation refuses to load ad-hoc Sparkle.framework (no Team ID).
    # Only notarization needs the runtime, and that needs a Developer ID anyway.
    SIGN=(--force)
    echo "warning: ad-hoc signing; macOS will re-ask for Keychain and Accessibility access after every rebuild." >&2
fi
# Inside out, no --deep: Sparkle's helpers, the framework, the CLI, then the app.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
codesign "${SIGN[@]}" -s "$IDENTITY" "$SPARKLE/Versions/B/Autoupdate"
codesign "${SIGN[@]}" -s "$IDENTITY" "$SPARKLE/Versions/B/Updater.app"
codesign "${SIGN[@]}" -s "$IDENTITY" "$SPARKLE"
codesign "${SIGN[@]}" -s "$IDENTITY" "$APP/Contents/MacOS/pasternak-cli"
codesign "${SIGN[@]}" -s "$IDENTITY" "$APP"
echo "Built $APP"

if [ "${1:-}" != "--no-install" ]; then
    DEST=/Applications/Pasternak.app
    pkill -x Pasternak 2>/dev/null || true
    rm -rf "$DEST"
    ditto "$APP" "$DEST"
    # Keep the `pasternak` command pointing at the installed copy.
    LINK="$HOME/.local/bin/pasternak"
    if [ -L "$LINK" ]; then ln -sf "$DEST/Contents/MacOS/pasternak-cli" "$LINK"; fi
    echo "Installed $DEST"
fi
