import Cocoa
import SwiftUI
import ServiceManagement

// MARK: - Constants -------------------------------------------------------

let CHROME_BIN = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

// MARK: - AppDelegate -----------------------------------------------------

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let store = ProfileStore()
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        store.reload()
        registerLoginItem()

        // Rebuild menu whenever profiles change (settings save / reload).
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(rebuildMenu),
            name: .profilesChanged,
            object: nil)
    }

    // MARK: Status item

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = makeMenuBarIcon()
            button.image?.isTemplate = true
            button.toolTip = "Persona — Chrome profile switcher"
        }
        rebuildMenu()
    }

    @objc private func rebuildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false

        if store.profiles.filter({ $0.visible }).isEmpty {
            let empty = NSMenuItem(
                title: "No Chrome profiles found",
                action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for profile in store.profiles where profile.visible {
                let item = NSMenuItem(
                    title: profile.displayName,
                    action: #selector(launchProfile(_:)),
                    keyEquivalent: profile.hotkey ?? "")
                item.target = self
                item.representedObject = profile.directory
                item.image = makeSwatch(letter: profile.letter, color: profile.color)
                if let sub = subtitle(for: profile) {
                    item.toolTip = sub
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let settings = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let reload = NSMenuItem(
            title: "Reload profiles from Chrome",
            action: #selector(reloadProfiles),
            keyEquivalent: "r")
        reload.target = self
        menu.addItem(reload)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "Quit Persona",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        menu.addItem(quit)

        statusItem.menu = menu
    }

    private func subtitle(for profile: DisplayProfile) -> String? {
        var parts: [String] = []
        if !profile.email.isEmpty { parts.append(profile.email) }
        parts.append("Chrome: \(profile.directory)")
        return parts.joined(separator: " • ")
    }

    // MARK: Actions

    @objc private func launchProfile(_ sender: NSMenuItem) {
        guard let dir = sender.representedObject as? String else { return }
        // Direct Process invocation: NSWorkspace.openApplication silently drops
        // the --profile-directory argument when Chrome is already running.
        let task = Process()
        task.executableURL = URL(fileURLWithPath: CHROME_BIN)
        task.arguments = ["--profile-directory=\(dir)"]
        do {
            try task.run()
        } catch {
            NSLog("Persona: failed to launch \(dir): \(error.localizedDescription)")
        }
    }

    @objc private func reloadProfiles() {
        store.reload()
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(store: store)
            let hosting = NSHostingController(rootView: view)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 460),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false)
            window.title = "Persona — Settings"
            window.contentViewController = hosting
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Login item

    private func registerLoginItem() {
        guard #available(macOS 13.0, *) else { return }
        do {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("Persona: failed to register login item: \(error.localizedDescription)")
        }
    }
}

// MARK: - Icon drawing ----------------------------------------------------

/// Monochrome Chrome silhouette for the menu bar (template image).
private func makeMenuBarIcon() -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size)
    image.lockFocus()
    defer { image.unlockFocus() }

    NSColor.black.setFill()

    let outer = NSBezierPath(ovalIn: NSRect(origin: .zero, size: size))
    let inner = NSBezierPath(ovalIn: NSRect(x: 6, y: 6, width: 6, height: 6))
    outer.append(inner.reversed)
    outer.windingRule = .evenOdd
    outer.fill()

    return image
}

/// Round colour swatch with a white centred letter, used as the menu-item icon.
private func makeSwatch(letter: String, color: NSColor) -> NSImage {
    let dim: CGFloat = 18
    let size = NSSize(width: dim, height: dim)
    let image = NSImage(size: size)

    image.lockFocus()
    defer { image.unlockFocus() }

    color.setFill()
    NSBezierPath(ovalIn: NSRect(origin: .zero, size: size)).fill()

    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11, weight: .bold),
        .foregroundColor: NSColor.white,
    ]
    let str = NSAttributedString(string: letter, attributes: attrs)
    let textSize = str.size()
    let origin = NSPoint(
        x: (dim - textSize.width)  / 2,
        y: (dim - textSize.height) / 2)
    str.draw(at: origin)

    return image
}

// MARK: - Entry -----------------------------------------------------------

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // Menu-bar only, no Dock icon
app.run()
