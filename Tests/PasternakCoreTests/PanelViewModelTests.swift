import Foundation
import Testing
@testable import PasternakCore

@MainActor
struct PanelViewModelTests {
    func key(_ code: UInt16, _ chars: String = "", cmd: Bool = false, shift: Bool = false) -> KeyInput {
        KeyInput(keyCode: code, characters: chars, command: cmd, shift: shift, control: false, option: false)
    }

    @Test func keymap() {
        #expect(PanelKeymap.command(for: key(123)) == .moveLeft)
        #expect(PanelKeymap.command(for: key(36, shift: true)) == .paste(plain: true))
        #expect(PanelKeymap.command(for: key(18, "1", cmd: true)) == .pasteIndex(0))
        #expect(PanelKeymap.command(for: key(51, cmd: true)) == .deleteSelected)
        #expect(PanelKeymap.command(for: key(0, "a")) == .typeText("a"))
        #expect(PanelKeymap.command(for: key(1, "s", cmd: true)) == .toggleSecret)
    }

    @Test func typingFiltersResetsSelectionAndEscapeClearsThenCloses() {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        store.add(Fx.item("alpha"))
        store.add(Fx.item("beta"))
        store.add(Fx.item("alpine"))
        let model = PanelViewModel(store: store)
        _ = model.handle(.moveRight)
        #expect(model.selectedIndex == 1)

        _ = model.handle(.typeText("al"))
        #expect(model.selectedIndex == 0)
        #expect(model.visibleItems.map(\.plainText) == ["alpine", "alpha"])

        #expect(model.handle(.escape) == .none)
        #expect(model.query.isEmpty)
        #expect(model.handle(.escape) == .close)
    }

    /// The user can hide what agents put in the history; their own copies stay.
    @Test func hideAgentItemsKeepsOnlyUserCopies() async {
        let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
        store.add(Fx.item("mine"))
        let ai = AIService(store: store, writeToPasteboard: { _ in }, authorizeReveal: { _ in true })
        _ = await ai.handle(.addText("from codex", agent: "Codex #1a2b"))
        let model = PanelViewModel(store: store)
        #expect(model.hasAgentItems)  // the filter is only offered when there is something to hide
        #expect(!PanelViewModel(store: HistoryStore(items: [Fx.item("only mine")], blobs: InMemoryBlobStore())).hasAgentItems)
        #expect(model.visibleItems.count == 2)
        model.hideAgentItems = true
        #expect(model.visibleItems.map(\.plainText) == ["mine"])
    }
}
