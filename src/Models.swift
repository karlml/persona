import Cocoa
import Combine

// MARK: - Discovery from Chrome's Local State -----------------------------

/// Raw profile information discovered from Chrome's `Local State` file.
struct ChromeProfile: Identifiable, Hashable {
    let directory: String       // e.g. "Profile 5", "Default"
    let chromeName: String      // The user-facing name Chrome shows
    let email: String           // Signed-in account email (may be empty)
    let chromeColor: NSColor?   // The avatar/highlight colour Chrome assigns

    var id: String { directory }
}

/// Reads `~/Library/Application Support/Google/Chrome/Local State` and
/// produces a list of `ChromeProfile` entries describing every profile
/// Chrome currently knows about.
enum ChromeProfileSource {

    static let localStateURL: URL = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library/Application Support/Google/Chrome/Local State")
    }()

    /// Decode Chrome's signed-int ARGB colour value (Java/Android-style).
    private static func decodeColor(_ raw: Int?) -> NSColor? {
        guard let raw = raw else { return nil }
        let argb = UInt32(bitPattern: Int32(truncatingIfNeeded: raw))
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >>  8) & 0xFF) / 255.0
        let b = CGFloat( argb        & 0xFF) / 255.0
        // Treat fully-transparent values as "no colour"
        guard a > 0 else { return nil }
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    static func discover() -> [ChromeProfile] {
        guard
            let data = try? Data(contentsOf: localStateURL),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let profile = json["profile"] as? [String: Any],
            let cache = profile["info_cache"] as? [String: [String: Any]]
        else {
            return []
        }

        var results: [ChromeProfile] = []
        for (dir, info) in cache {
            let name  = (info["name"]      as? String) ?? dir
            let email = (info["user_name"] as? String) ?? ""

            // Prefer the user-chosen highlight colour, fall back to the auto avatar fill
            let colorInt = (info["profile_highlight_color"] as? Int)
                        ?? (info["default_avatar_fill_color"] as? Int)
            let color = decodeColor(colorInt)

            // Skip the empty "Default" placeholder if it has no signed-in account
            // and its display name is the bland default.
            if dir == "Default" && email.isEmpty && name == "Person 1" {
                continue
            }

            results.append(ChromeProfile(
                directory: dir,
                chromeName: name,
                email: email,
                chromeColor: color))
        }
        // Stable ordering by directory name so the menu doesn't shuffle randomly
        return results.sorted { $0.directory < $1.directory }
    }
}

// MARK: - Persisted overrides ---------------------------------------------

/// User-editable overrides for a single Chrome profile, stored on disk.
/// Any property left `nil` falls back to Chrome's value for that profile.
struct ProfileOverride: Codable, Equatable {
    var hidden: Bool       = false
    var displayName: String? = nil
    var letter: String?      = nil
    var hexColor: String?    = nil      // "#RRGGBB"
    var hotkey: String?      = nil      // "1"…"9", or nil
    var sortOrder: Int?      = nil
}

/// Loads/saves the override JSON keyed by Chrome profile directory.
enum OverridesStore {

    static let storeURL: URL = {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Persona", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir,
                                                 withIntermediateDirectories: true)
        return dir.appendingPathComponent("overrides.json")
    }()

    static func load() -> [String: ProfileOverride] {
        guard
            let data = try? Data(contentsOf: storeURL),
            let dict = try? JSONDecoder().decode([String: ProfileOverride].self, from: data)
        else {
            return [:]
        }
        return dict
    }

    static func save(_ dict: [String: ProfileOverride]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(dict) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }
}

// MARK: - Display model ---------------------------------------------------

/// What the menu actually shows for a single profile, after merging
/// auto-discovered Chrome data with the user's overrides.
struct DisplayProfile: Identifiable, Equatable {
    let directory: String
    var visible: Bool
    var displayName: String      // What's shown in the menu (override or Chrome's name)
    var customName: String       // Override only ("" = use Chrome's name as placeholder)
    let chromeName: String       // Chrome's own name (placeholder/reset target)
    let email: String
    var letter: String           // What's shown in the swatch
    var color: NSColor
    var hotkey: String?          // "1"…"9" or nil

    var id: String { directory }
}

// MARK: - Combined store --------------------------------------------------

extension Notification.Name {
    static let profilesChanged = Notification.Name("PersonaProfilesChanged")
}

/// Source of truth for the menu and the Settings UI.
/// Owned by the AppDelegate; observed by SwiftUI.
final class ProfileStore: ObservableObject {

    /// SwiftUI binds directly into this array; mutations from the UI are
    /// persisted via `saveCurrent()` which the row views call after edits.
    @Published var profiles: [DisplayProfile] = []

    /// Reload from Chrome + overrides. Cheap; safe to call on every menu open.
    func reload() {
        let chromeProfiles = ChromeProfileSource.discover()
        let overrides      = OverridesStore.load()

        let merged: [DisplayProfile] = chromeProfiles.map { cp in
            let ov = overrides[cp.directory] ?? ProfileOverride()
            // Prefer the user-chosen display name; the auto-letter follows it
            // so renaming "Person 2" → "Eyr" gives you "E", not "P".
            let displayName = ov.displayName?.nonEmpty ?? cp.chromeName
            let derivedLetter = String(displayName.prefix(1)).uppercased()
            return DisplayProfile(
                directory:   cp.directory,
                visible:    !ov.hidden,
                displayName: displayName,
                customName:  ov.displayName ?? "",
                chromeName:  cp.chromeName,
                email:       cp.email,
                letter:      ov.letter?.nonEmpty ?? derivedLetter,
                color:       ov.hexColor.flatMap(NSColor.init(hexString:))
                                ?? cp.chromeColor
                                ?? Self.fallbackColor(for: cp.directory),
                hotkey:      ov.hotkey)
        }

        // Apply override sortOrder, falling back to discovery order
        let sorted = merged.sorted { lhs, rhs in
            let l = overrides[lhs.directory]?.sortOrder ?? Int.max
            let r = overrides[rhs.directory]?.sortOrder ?? Int.max
            if l != r { return l < r }
            return lhs.directory < rhs.directory
        }

        profiles = sorted
        NotificationCenter.default.post(name: .profilesChanged, object: nil)
    }

    /// Persist the current array as overrides, then reload.
    func saveCurrent() {
        var dict: [String: ProfileOverride] = OverridesStore.load()
        for (idx, p) in profiles.enumerated() {
            var ov = dict[p.directory] ?? ProfileOverride()
            ov.hidden      = !p.visible
            ov.displayName = p.customName.isEmpty ? nil : p.customName
            // Only persist the letter if it differs from what we'd auto-derive
            // from the display name — so changing the name later auto-updates
            // the letter without leaving stale overrides behind.
            let derivedLetter = String(p.displayName.prefix(1)).uppercased()
            ov.letter      = (p.letter == derivedLetter) ? nil : p.letter
            ov.hexColor    = p.color.hexString
            ov.hotkey      = p.hotkey
            ov.sortOrder   = idx
            dict[p.directory] = ov
        }
        OverridesStore.save(dict)
        reload()
    }

    /// Wipe all overrides for a given directory.
    func resetRow(_ directory: String) {
        var dict = OverridesStore.load()
        dict.removeValue(forKey: directory)
        OverridesStore.save(dict)
        reload()
    }

    func move(from source: IndexSet, to destination: Int) {
        profiles.move(fromOffsets: source, toOffset: destination)
        saveCurrent()
    }

    private static let palette: [NSColor] = [
        NSColor(srgbRed: 0x48/255, green: 0x96/255, blue: 0xF8/255, alpha: 1),  // blue
        NSColor(srgbRed: 0x5F/255, green: 0x0C/255, blue: 0x2C/255, alpha: 1),  // burgundy
        NSColor(srgbRed: 0x0F/255, green: 0x9D/255, blue: 0x58/255, alpha: 1),  // green
        NSColor(srgbRed: 0xFF/255, green: 0x90/255, blue: 0x2A/255, alpha: 1),  // orange
        NSColor(srgbRed: 0x9C/255, green: 0x27/255, blue: 0xB0/255, alpha: 1),  // purple
        NSColor(srgbRed: 0x00/255, green: 0xAC/255, blue: 0xC1/255, alpha: 1),  // teal
    ]

    /// Deterministic fallback colour for profiles Chrome didn't supply one for.
    private static func fallbackColor(for directory: String) -> NSColor {
        let hash = abs(directory.hashValue)
        return palette[hash % palette.count]
    }
}

// MARK: - Small helpers ---------------------------------------------------

private extension String {
    /// Returns nil if empty, otherwise self. Useful for `nil`-coalescing chains.
    var nonEmpty: String? { isEmpty ? nil : self }
}

extension NSColor {
    /// Convert any colour to "#RRGGBB" in sRGB space.
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        let r = Int(round(c.redComponent   * 255))
        let g = Int(round(c.greenComponent * 255))
        let b = Int(round(c.blueComponent  * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Parse "#RRGGBB" or "RRGGBB". Returns nil on malformed input.
    convenience init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255
        let g = CGFloat((value >>  8) & 0xFF) / 255
        let b = CGFloat( value        & 0xFF) / 255
        self.init(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}
