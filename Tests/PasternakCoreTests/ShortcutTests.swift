import Foundation
import Testing
@testable import PasternakCore

struct ShortcutTests {
    @Test func savesRejectsConflictsAndResets() {
        let suite = "shortcuts-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = ShortcutStore(suiteName: suite)
        #expect(store.shortcut(for: .openPanel)?.display == "⇧⌘V")

        let ctrlOptV = Shortcut(keyCode: 9, modifiers: [.control, .option], key: "v")
        #expect(store.set(ctrlOptV, for: .openPanel) == .saved)
        #expect(store.shortcut(for: .openPanel)?.display == "⌃⌥V")

        // A bare key or ⇧+key would fire while typing; another action's shortcut can't be reused.
        #expect(store.set(Shortcut(keyCode: 9, modifiers: [.shift], key: "V"), for: .captureArea) == .invalid)
        #expect(store.set(ctrlOptV, for: .captureArea) == .conflict(.openPanel))

        #expect(store.set(nil, for: .recordScreen) == .saved)
        #expect(store.shortcut(for: .recordScreen) == nil)

        store.resetAll()
        #expect(store.shortcut(for: .openPanel) == ShortcutAction.openPanel.defaultShortcut)
        #expect(store.shortcut(for: .recordScreen)?.display == "⌥⇧5")
    }
}
