#!/usr/bin/env bash
# Build → sign → notarize → staple → package Persona for distribution.
#
# Prerequisites (one-time setup):
#   1. Developer ID Application certificate installed in your login keychain.
#      Verify with:  security find-identity -v -p codesigning
#
#   2. App-specific password from appleid.apple.com saved to a notarytool
#      keychain profile. Run once:
#
#        xcrun notarytool store-credentials PersonaNotary \
#            --apple-id "you@example.com" \
#            --team-id  "ABCD1234EF" \
#            --password "xxxx-xxxx-xxxx-xxxx"
#
#   3. Environment variables (or pass on the command line):
#        SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#        NOTARY_PROFILE="PersonaNotary"
#
# Usage:
#   ./release.sh                               # uses env vars above
#   ./release.sh "Developer ID Application: Karl Martin Lind (TEAMID)" PersonaNotary
#
# Outputs (in dist/):
#   Persona-<version>.dmg     <-- upload this to Gumroad
#   Persona-<version>.zip     <-- alternative for GitHub Releases
#   Persona-<version>-checksums.txt

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="$PROJECT_DIR/dist"
APP_NAME="Persona.app"
APP_DIR="$HOME/Applications/$APP_NAME"

SIGN_IDENTITY="${1:-${SIGN_IDENTITY:-}}"
NOTARY_PROFILE="${2:-${NOTARY_PROFILE:-PersonaNotary}}"
VERSION="${VERSION:-$(date +%Y.%m.%d)}"

if [[ -z "$SIGN_IDENTITY" || "$SIGN_IDENTITY" == "-" ]]; then
    echo "ERROR: A real Developer ID identity is required for release." >&2
    echo "       Pass it as the first argument or set SIGN_IDENTITY." >&2
    echo
    echo "Available signing identities on this Mac:" >&2
    security find-identity -v -p codesigning >&2 || true
    exit 1
fi

echo "==> Release version : $VERSION"
echo "==> Sign identity   : $SIGN_IDENTITY"
echo "==> Notary profile  : $NOTARY_PROFILE"

# ---------------------------------------------------------------- 1. build + sign

"$PROJECT_DIR/build.sh" "$SIGN_IDENTITY"

# ---------------------------------------------------------------- 2. notarize

mkdir -p "$DIST_DIR"
ZIP_FOR_NOTARY="$DIST_DIR/Persona-notary.zip"
echo "==> Zipping for notarization…"
ditto -c -k --keepParent "$APP_DIR" "$ZIP_FOR_NOTARY"

echo "==> Submitting to Apple's notary service (this typically takes 1–5 min)…"
xcrun notarytool submit "$ZIP_FOR_NOTARY" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait

# ---------------------------------------------------------------- 3. staple

echo "==> Stapling notarization ticket…"
xcrun stapler staple "$APP_DIR"
xcrun stapler validate "$APP_DIR"

spctl --assess --type execute --verbose=2 "$APP_DIR" || {
    echo "ERROR: Gatekeeper rejected the notarized app — investigate above." >&2
    exit 1
}

# ---------------------------------------------------------------- 4. package

rm -f "$ZIP_FOR_NOTARY"
ZIP_OUT="$DIST_DIR/Persona-$VERSION.zip"
DMG_OUT="$DIST_DIR/Persona-$VERSION.dmg"

echo "==> Packaging .zip…"
ditto -c -k --keepParent "$APP_DIR" "$ZIP_OUT"

echo "==> Packaging .dmg…"
DMG_STAGING="$(mktemp -d)/Persona"
mkdir -p "$DMG_STAGING"
cp -R "$APP_DIR" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

rm -f "$DMG_OUT"
hdiutil create \
    -volname "Persona $VERSION" \
    -srcfolder "$DMG_STAGING" \
    -ov -format UDZO \
    "$DMG_OUT"
rm -rf "$(dirname "$DMG_STAGING")"

# Sign the DMG itself so Gatekeeper trusts the download too
codesign --sign "$SIGN_IDENTITY" --timestamp "$DMG_OUT"
xcrun notarytool submit "$DMG_OUT" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait
xcrun stapler staple "$DMG_OUT"

# ---------------------------------------------------------------- 5. checksums

echo "==> Generating checksums…"
{
    echo "Persona $VERSION"
    echo "Built: $(date)"
    echo
    cd "$DIST_DIR"
    shasum -a 256 "Persona-$VERSION.dmg" "Persona-$VERSION.zip"
} > "$DIST_DIR/Persona-$VERSION-checksums.txt"

echo
echo "==> Done."
echo "    DMG: $DMG_OUT"
echo "    ZIP: $ZIP_OUT"
echo "    SHA: $DIST_DIR/Persona-$VERSION-checksums.txt"
echo
echo "Upload Persona-$VERSION.dmg to Gumroad."
