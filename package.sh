#!/usr/bin/env bash
# Package the current ad-hoc-signed Persona.app for internal sharing.
#
# Produces in dist/:
#   Persona-<version>.dmg   <- nicest install UX
#   Persona-<version>.zip   <- alternative (some chat tools strip .dmg)
#   INSTALL.txt             <- bypass instructions for Gatekeeper
#   checksums.txt           <- SHA-256 of the artifacts
#
# This is for INTERNAL testing only. For public release use ./release.sh
# with a Developer ID identity + notarization.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="$PROJECT_DIR/dist"
APP_DIR="$HOME/Applications/Persona.app"
VERSION="${VERSION:-$(date +%Y.%m.%d)}"

echo "==> Building latest ad-hoc Persona…"
"$PROJECT_DIR/build.sh"

mkdir -p "$DIST_DIR"
rm -f "$DIST_DIR/Persona-"*.zip "$DIST_DIR/Persona-"*.dmg \
      "$DIST_DIR/INSTALL.txt" "$DIST_DIR/checksums.txt"

ZIP_OUT="$DIST_DIR/Persona-$VERSION.zip"
DMG_OUT="$DIST_DIR/Persona-$VERSION.dmg"

echo "==> Packaging .zip…"
ditto -c -k --keepParent "$APP_DIR" "$ZIP_OUT"

echo "==> Packaging .dmg…"
DMG_STAGING="$(mktemp -d)/Persona"
mkdir -p "$DMG_STAGING"
cp -R "$APP_DIR" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
    -volname "Persona $VERSION" \
    -srcfolder "$DMG_STAGING" \
    -ov -format UDZO \
    "$DMG_OUT" >/dev/null
rm -rf "$(dirname "$DMG_STAGING")"

echo "==> Writing INSTALL.txt…"
cat > "$DIST_DIR/INSTALL.txt" <<'README'
Persona — internal test build
=============================

Persona is a small menu-bar app that lets you switch between Chrome
profiles with one click. Source: https://github.com/karlmartinlind/persona
(or whatever the URL ends up being).

Requirements
------------
- macOS 13 (Ventura) or newer
- Google Chrome installed at /Applications/Google Chrome.app

Install (DMG)
-------------
1. Double-click Persona-<version>.dmg
2. Drag the Persona icon onto the Applications shortcut
3. Eject the disk image
4. Open Applications, find Persona, and try to launch it
5. macOS will say "Persona cannot be opened because it is from an
   unidentified developer" or similar. This is expected for this
   internal build (it isn't notarized yet).

   To allow it:
       System Settings  →  Privacy & Security
       Scroll to the bottom: "Persona was blocked..."
       Click "Open Anyway"
       Confirm in the dialog that follows.

   You only need to do this once.

Install (ZIP)
-------------
1. Unzip Persona-<version>.zip
2. Drag Persona.app into /Applications
3. Same Gatekeeper steps as above on first launch.

First-run
---------
- Persona runs in your menu bar (Chrome silhouette icon, top-right).
  No Dock icon, no main window.
- Click the icon to see your Chrome profiles. Click any to switch.
- Click "Settings…" to rename, recolour, hide or hotkey profiles.
- Persona registers itself as a login item the first time you run it.

Uninstall
---------
1. Quit Persona from its menu  →  "Quit Persona"
2. Delete /Applications/Persona.app
3. (Optional) delete ~/Library/Application Support/Persona/

Issues
------
File anything weird back to Karl. Especially:
- A profile that's missing or has the wrong account
- Anything that crashes
- Settings edits that don't stick after closing the window
README

echo "==> Generating checksums…"
{
    echo "Persona $VERSION (ad-hoc test build)"
    echo "Built: $(date)"
    echo
    cd "$DIST_DIR"
    shasum -a 256 "Persona-$VERSION.dmg" "Persona-$VERSION.zip"
} > "$DIST_DIR/checksums.txt"

echo
echo "==> Done. Files for the team:"
ls -la "$DIST_DIR"
echo
echo "Send these:"
echo "   $DMG_OUT"
echo "   $DIST_DIR/INSTALL.txt"
