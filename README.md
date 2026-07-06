# Persona

A tiny native macOS menu-bar launcher for Google Chrome profiles.

- Auto-discovers every profile from Chrome's `Local State` file
- Drops down a colour-coded list with optional `⌘1`…`⌘9` hotkeys
- Switches Chrome profiles reliably, even when Chrome is already running
- Native AppKit + SwiftUI Settings window for renaming, recolouring, hiding,
  reordering and assigning hotkeys to profiles
- Auto-launches at login (registers itself via `SMAppService` on first run)

## Layout

```
persona/
├── README.md
├── build.sh                  # local build + sign + install + launch
├── release.sh                # build + Developer-ID sign + notarize + staple + .dmg/.zip
├── Persona.entitlements      # hardened-runtime entitlements for notarization
├── generate_icon.py          # produces app.icns from scratch (Pillow + iconutil)
└── src/
    ├── main.swift            # AppDelegate, NSStatusItem, menu, login item
    ├── Models.swift          # Chrome discovery, overrides store, ProfileStore
    └── SettingsView.swift    # SwiftUI Settings UI hosted in NSWindow
```

## Build & install

```bash
./build.sh
```

This compiles the Swift sources, assembles `~/Applications/Persona.app`,
generates the `.icns` icon, ad-hoc signs the bundle, removes any legacy
`Chrome Profiles.app` / `Chrome - *.app` launchers, and opens Persona.

## Releasing on Gumroad / GitHub

Prerequisites (one-time):

1. **Developer ID Application** certificate installed in your login keychain.
   Create at <https://developer.apple.com/account/resources/certificates/add>.
   Verify with `security find-identity -v -p codesigning` — you should see
   a `Developer ID Application: …` line.

2. **App-specific password** from <https://appleid.apple.com> → Sign-In and
   Security → App-Specific Passwords → "+", labelled e.g. `Persona notary`.

3. Save it to a `notarytool` keychain profile (one-time):

   ```bash
   xcrun notarytool store-credentials PersonaNotary \
       --apple-id "you@example.com" \
       --team-id  "ABCD1234EF" \
       --password "xxxx-xxxx-xxxx-xxxx"
   ```

Then ship a release with one command:

```bash
./release.sh "Developer ID Application: Your Name (TEAMID)" PersonaNotary
```

This builds, signs with hardened runtime, submits to Apple's notary service
(typically 1–5 minutes), staples the ticket, and produces:

```
dist/Persona-<version>.dmg     ← upload to Gumroad
dist/Persona-<version>.zip     ← alternative for GitHub Releases
dist/Persona-<version>-checksums.txt
```

The `.dmg` is also signed and notarized so the download itself shows no
Gatekeeper warning to your buyers.

## Persisted overrides

User customisations live at:

```
~/Library/Application Support/Persona/overrides.json
```

Each entry is keyed by Chrome's profile directory (`Profile 5`, `Default`, …)
and contains any of `hidden`, `displayName`, `letter`, `hexColor`, `hotkey`,
`sortOrder`. Anything missing falls back to Chrome's own data.

## Requirements

- macOS 13 or later
- Google Chrome installed at `/Applications/Google Chrome.app`
- Python 3 with [Pillow](https://pillow.readthedocs.io/) (`brew install pillow`)
  — only needed to (re)generate the icon
