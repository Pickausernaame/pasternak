import AppKit
import PasternakCore
import SwiftUI

/// Settings › General › Shortcuts: one row per action. Click a shortcut, then type the new one.
/// Esc cancels, Delete turns the shortcut off.
struct ShortcutsSection: View {
    @State private var store = ShortcutStore()
    @State private var version = 0  // bumped after every change so the rows re-read the store

    var body: some View {
        Section {
            ForEach(ShortcutAction.allCases, id: \.self) { action in
                LabeledContent(action.title) {
                    ShortcutRecorder(action: action, store: store, onChange: changed)
                        .id("\(action.rawValue)-\(version)")
                }
            }
            Button("Restore Defaults") {
                store.resetAll()
                changed()
            }
        } header: {
            Text("Shortcuts")
        } footer: {
            Text("Click a shortcut and type a new one with ⌘, ⌥ or ⌃. Esc cancels, Delete turns it off.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func changed() {
        version += 1
        NotificationCenter.default.post(name: .shortcutsChanged, object: nil)
    }
}

private struct ShortcutRecorder: View {
    let action: ShortcutAction
    let store: ShortcutStore
    let onChange: () -> Void
    @State private var recording = false
    @State private var message: String?
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            if let message {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
            Button(recording ? "Type shortcut…" : store.shortcut(for: action)?.display ?? "None") {
                recording ? stop() : start()
            }
            .frame(minWidth: 110)
        }
        .onDisappear { stop() }
    }

    private func start() {
        message = nil
        recording = true
        // Let the current global shortcut reach this window instead of firing.
        NotificationCenter.default.post(name: .shortcutsChanged, object: nil, userInfo: ["suspend": true])
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event) }
            return nil
        }
    }

    private func stop() {
        guard recording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        NotificationCenter.default.post(name: .shortcutsChanged, object: nil)
    }

    private func handle(_ event: NSEvent) {
        switch event.keyCode {
        case 53:  // Esc
            stop()
        case 51, 117:  // Delete, Forward Delete
            store.set(nil, for: action)
            stop()
            onChange()
        default:
            let flags = event.modifierFlags
            var mods: Shortcut.Modifiers = []
            if flags.contains(.command) { mods.insert(.command) }
            if flags.contains(.shift) { mods.insert(.shift) }
            if flags.contains(.option) { mods.insert(.option) }
            if flags.contains(.control) { mods.insert(.control) }
            let key = event.charactersIgnoringModifiers.flatMap { $0.isEmpty ? nil : $0 } ?? "?"
            let shortcut = Shortcut(keyCode: event.keyCode, modifiers: mods, key: key)
            switch store.set(shortcut, for: action) {
            case .saved:
                message = nil
                stop()
                onChange()
            case .invalid:
                message = "Add ⌘, ⌥ or ⌃"
                NSSound.beep()
            case .conflict(let other):
                message = "Used by \(other.title)"
                NSSound.beep()
            }
        }
    }
}

extension Notification.Name {
    static let shortcutsChanged = Notification.Name("PasternakShortcutsChanged")
}
