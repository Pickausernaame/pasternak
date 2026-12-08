#!/bin/bash
# Builds build/Pasternak-<version>.dmg: drag-to-Applications window, signed with your Developer ID and
# notarized when possible. Notarization uses the Keychain profile "pasternak", made once with
#   xcrun notarytool store-credentials pasternak --apple-id <Apple ID> --team-id <Team ID>
# Without a Developer ID certificate or that profile the DMG is still built, unsigned / not notarized.
# A notarized build also updates docs/appcast.xml (Sparkle feed at https://pasternak.app/appcast.xml, deployed by scripts/deploy-site.sh), signed with the
# EdDSA key "pasternak" in the login Keychain.
#   scripts/release.sh            build, sign, notarize, update docs/appcast.xml; publishes nothing
#   scripts/release.sh --publish  also creates the GitHub release v<version> with the DMG, then deploys docs/ (site +
#                                 appcast) with scripts/deploy-site.sh. The release goes first so the feed never
#                                 points at a DMG that isn't downloadable yet. Commit docs/appcast.xml afterwards.
set -euo pipefail
PUBLISH=false
[ "${1:-}" = "--publish" ] && PUBLISH=true
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/.."

# Fail before the long build and notarization if the release would have no notes.
if $PUBLISH && [ -z "$(scripts/changelog-notes.sh "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)")" ]; then
    echo "error: add a section for this version to CHANGELOG.md before publishing." >&2
    exit 1
fi

scripts/bundle.sh --no-install
APP=build/Pasternak.app
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
DMG="build/Pasternak-$VERSION.dmg"
RW=build/Pasternak-rw.dmg
VOLUME=Pasternak

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Pasternak.app"
ln -s /Applications "$STAGE/Applications"
mkdir "$STAGE/.background"
cp scripts/dmg/background.tiff "$STAGE/.background/background.tiff"

[ -d "/Volumes/$VOLUME" ] && hdiutil detach "/Volumes/$VOLUME" -quiet || true
rm -f "$RW" "$DMG"
hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW" -quiet
hdiutil attach "$RW" -readwrite -noverify -noautoopen -quiet

# Window layout is stored in the volume's .DS_Store by Finder (macOS may ask to let this script control Finder).
if ! osascript <<APPLESCRIPT
tell application "Finder"
    tell disk "$VOLUME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 840, 548}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set text size of opts to 13
        set background picture of opts to file ".background:background.tiff"
        set position of item "Pasternak.app" of container window to {170, 190}
        set position of item "Applications" of container window to {470, 190}
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT
then
    echo "warning: couldn't lay out the DMG window (Finder automation denied?); icons will use Finder's defaults." >&2
fi
sync
hdiutil detach "/Volumes/$VOLUME" -quiet
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" -quiet
rm -f "$RW"

IDENTITY=$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application: .*\)/\1/p' | head -1)
if [ -z "$IDENTITY" ]; then
    echo "warning: no Developer ID certificate: $DMG is not signed or notarized; Gatekeeper will block it on other Macs." >&2
    echo "Built $DMG"
    exit 0
fi
codesign --timestamp -s "$IDENTITY" "$DMG"
if xcrun notarytool history --keychain-profile pasternak >/dev/null 2>&1; then
    xcrun notarytool submit "$DMG" --keychain-profile pasternak --wait
    xcrun stapler staple "$DMG"
    spctl -a -t open --context context:primary-signature -v "$DMG"
else
    echo "warning: no notarytool profile \"pasternak\"; $DMG is signed but not notarized, appcast not updated." >&2
    echo "Built $DMG"
    exit 0
fi

FEED=build/appcast
rm -rf "$FEED" && mkdir -p "$FEED"
[ -f docs/appcast.xml ] && cp docs/appcast.xml "$FEED/"
cp "$DMG" "$FEED/"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account pasternak \
    --download-url-prefix "https://github.com/Pickausernaame/pasternak/releases/download/v$VERSION/" "$FEED"
cp "$FEED/appcast.xml" docs/appcast.xml
echo "Updated docs/appcast.xml"
echo "Built $DMG"

if $PUBLISH; then
    # Pasternak.dmg is the same file under a fixed name, so releases/latest/download/Pasternak.dmg always works.
    cp "$DMG" build/Pasternak.dmg
    NOTES=$(scripts/changelog-notes.sh "$VERSION")
    gh release create "v$VERSION" "$DMG" build/Pasternak.dmg --repo Pickausernaame/pasternak --title "Pasternak $VERSION" \
        --notes "$NOTES" --generate-notes
    scripts/deploy-site.sh
    echo "Published v$VERSION. Commit docs/appcast.xml."
else
    echo "To publish: scripts/release.sh --publish (or gh release create v$VERSION + scripts/deploy-site.sh)."
fi
