import SwiftUI
import AppKit

/// SwiftUI Settings UI hosted inside an NSWindow.
/// Edits are debounced and saved automatically; reordering is saved immediately.
struct SettingsView: View {

    @ObservedObject var store: ProfileStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Divider()

            // Column titles
            HStack(spacing: 12) {
                Text("Show").frame(width: 38, alignment: .leading)
                Text("Color").frame(width: 50, alignment: .leading)
                Text("Letter").frame(width: 46, alignment: .leading)
                Text("Display name").frame(width: 160, alignment: .leading)
                Text("Hotkey").frame(width: 80, alignment: .leading)
                Text("Email").frame(maxWidth: .infinity, alignment: .leading)
                Text("").frame(width: 60)
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            List {
                ForEach($store.profiles) { $profile in
                    ProfileRow(profile: $profile, store: store)
                        .listRowSeparator(.hidden)
                }
                .onMove { src, dst in store.move(from: src, to: dst) }
            }
            .listStyle(.plain)

            Divider()

            footer
        }
        .frame(minWidth: 720, minHeight: 420)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Persona").font(.title2).bold()
                Text("Profiles shown in your menu bar dropdown.")
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                store.reload()
            } label: {
                Label("Reload from Chrome", systemImage: "arrow.clockwise")
            }
        }
        .padding(16)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Drag rows to reorder. Hidden profiles stay in Chrome — they're just removed from the menu.")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack(alignment: .center, spacing: 12) {
                aboutBlock
                Spacer()
                Button("Done") {
                    NSApp.keyWindow?.close()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
    }

    private var aboutBlock: some View {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "—"
        let copyright = (info?["NSHumanReadableCopyright"] as? String) ?? ""
        return VStack(alignment: .leading, spacing: 1) {
            Text("Persona \(version)")
                .font(.caption).bold()
                .foregroundColor(.secondary)
            if !copyright.isEmpty {
                Text(copyright)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Text("A menu-bar launcher for Google Chrome profiles.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }
}

private struct ProfileRow: View {
    @Binding var profile: DisplayProfile
    @ObservedObject var store: ProfileStore

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $profile.visible)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .frame(width: 38, alignment: .leading)
                .onChange(of: profile.visible) { _ in store.saveCurrent() }

            ColorPicker("", selection: Binding(
                get:  { Color(profile.color) },
                set:  { newValue in
                    profile.color = NSColor(newValue)
                    store.saveCurrent()
                }))
                .labelsHidden()
                .frame(width: 50, alignment: .leading)

            TextField("", text: $profile.letter)
                .textFieldStyle(.roundedBorder)
                .frame(width: 46)
                .onChange(of: profile.letter) { newValue in
                    // Force single uppercase character
                    let trimmed = String(newValue.prefix(1)).uppercased()
                    if trimmed != profile.letter {
                        profile.letter = trimmed   // recursive onChange handles save
                        return
                    }
                    store.saveCurrent()
                }

            TextField(profile.chromeName, text: $profile.customName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
                .onChange(of: profile.customName) { newValue in
                    let oldDisplayName = profile.displayName
                    let oldDerivedLetter = String(oldDisplayName.prefix(1)).uppercased()
                    let newDisplayName = newValue.isEmpty ? profile.chromeName : newValue
                    profile.displayName = newDisplayName
                    // If the letter still matches the *old* auto-derived value
                    // the user hasn't customised it — pull it forward.
                    if profile.letter == oldDerivedLetter {
                        profile.letter = String(newDisplayName.prefix(1)).uppercased()
                    }
                    store.saveCurrent()
                }

            Picker("", selection: $profile.hotkey) {
                Text("None").tag(String?.none)
                ForEach(1...9, id: \.self) { i in
                    Text("⌘\(i)").tag(String?("\(i)"))
                }
            }
            .labelsHidden()
            .frame(width: 80)
            .onChange(of: profile.hotkey) { _ in store.saveCurrent() }

            Text(profile.email.isEmpty ? "—" : profile.email)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("Reset") {
                store.resetRow(profile.directory)
            }
            .frame(width: 60)
        }
        .padding(.vertical, 2)
    }
}
