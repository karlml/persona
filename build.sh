#!/usr/bin/env bash
# Build, sign and install Persona.app into ~/Applications.
#
# Usage:
#   ./build.sh                 # ad-hoc signature (works on this Mac only)
#   ./build.sh "Developer ID Application: My Name (TEAMID)"
#                              # sign with a Developer ID for distribution
#
# After running, the app is at:  ~/Applications/Persona.app
# A login item is registered automatically the first time you launch it.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_DIR="$PROJECT_DIR/src"
APP_NAME="Persona.app"
APP_DIR="$HOME/Applications/$APP_NAME"
BUNDLE_ID="com.karlmartinlind.persona"
EXEC_NAME="Persona"
SIGN_IDENTITY="${1:--}"   # default to "-" (ad-hoc)
APP_VERSION="${VERSION:-$(date +%Y.%m.%d)}"

echo "==> Project dir : $PROJECT_DIR"
echo "==> Install dest: $APP_DIR"
echo "==> Sign identity: $SIGN_IDENTITY"

# ---------------------------------------------------------------- compile

BUILD_TMP="$(mktemp -d)"
trap 'rm -rf "$BUILD_TMP"' EXIT

echo "==> Compiling Swift sources…"
swiftc -O \
    -target arm64-apple-macos13 \
    -o "$BUILD_TMP/$EXEC_NAME" \
    "$SRC_DIR/Models.swift" \
    "$SRC_DIR/SettingsView.swift" \
    "$SRC_DIR/main.swift" \
    -framework Cocoa \
    -framework SwiftUI \
    -framework ServiceManagement

# ---------------------------------------------------------------- bundle

echo "==> Assembling app bundle…"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

mv "$BUILD_TMP/$EXEC_NAME" "$APP_DIR/Contents/MacOS/$EXEC_NAME"
chmod +x "$APP_DIR/Contents/MacOS/$EXEC_NAME"

# ---------------------------------------------------------------- icon

echo "==> Generating icon…"
python3 "$PROJECT_DIR/generate_icon.py" "$APP_DIR/Contents/Resources/app.icns"

# ---------------------------------------------------------------- plist

echo "==> Writing Info.plist…"
cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleDisplayName</key><string>Persona</string>
    <key>CFBundleExecutable</key><string>$EXEC_NAME</string>
    <key>CFBundleIconFile</key><string>app</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Persona</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$APP_VERSION</string>
    <key>CFBundleVersion</key><string>$APP_VERSION</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Karl Martin Lind</string>
</dict>
</plist>
PLIST

# ---------------------------------------------------------------- cleanup quarantine

xattr -dr com.apple.quarantine "$APP_DIR" 2>/dev/null || true

# ---------------------------------------------------------------- sign

echo "==> Code signing ($SIGN_IDENTITY)…"
ENTITLEMENTS="$PROJECT_DIR/Persona.entitlements"

# Hardened runtime (--options runtime) is required for notarization.
# --timestamp embeds a secure timestamp so the signature stays valid past cert expiry.
SIGN_FLAGS=(--force --deep --options runtime --entitlements "$ENTITLEMENTS")
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    SIGN_FLAGS+=(--timestamp)
else
    echo "    (ad-hoc signature — works on this Mac only; not notarizable)"
fi

codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_IDENTITY" "$APP_DIR"

codesign --verify --deep --strict --verbose=2 "$APP_DIR" || {
    echo "WARNING: code signature verification failed" >&2
}

# ---------------------------------------------------------------- prune old apps

echo "==> Removing legacy launcher apps…"
for old in \
    "$HOME/Applications/Chrome Profiles.app" \
    "$HOME/Desktop/Chrome - Eyr.app" \
    "$HOME/Desktop/Chrome - Abel.app" \
    "$HOME/Desktop/Chrome - Karl.app" \
    "$HOME/Desktop/Chrome - EYR.app" \
    "$HOME/Desktop/Chrome - GMAIL.app" \
    "$HOME/Desktop/Chrome - ABEL.app"
do
    if [[ -e "$old" ]]; then
        echo "    rm -rf $old"
        rm -rf "$old"
    fi
done

# Kill any orphaned legacy processes still occupying a menu-bar slot,
# and remove the matching login item so it doesn't relaunch at boot.
pkill -x ChromeProfiles 2>/dev/null || true
osascript -e 'tell application "System Events" to delete login item "Chrome Profiles"' \
    >/dev/null 2>&1 || true

# Restart Persona so the user sees the freshly built version immediately.
pkill -x Persona 2>/dev/null || true
sleep 0.3

echo
echo "==> Done."
echo "   Launching Persona…"
open "$APP_DIR"
