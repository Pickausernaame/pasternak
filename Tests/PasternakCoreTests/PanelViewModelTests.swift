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

/// ⇧-click and ⇧←/→ pick several cards; Return pastes them in the order they were picked.
@MainActor @Test func pickingSeveralCardsPastesThemInPickOrder() {
    let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
    for (i, s) in ["a", "b", "c"].enumerated() { store.add(Fx.item(s, at: Fx.now.addingTimeInterval(Double(i)))) }
    let model = PanelViewModel(store: store)  // visible newest first: c, b, a
    #expect(PanelKeymap.command(for: KeyInput(keyCode: 124, characters: "", command: false, shift: true,
                                              control: false, option: false)) == .extendRight)

    _ = model.handle(.extendRight)
    #expect(model.picked.map(\.plainText) == ["c", "b"])
    model.togglePick(2)
    model.togglePick(0)
    #expect(model.picked.map(\.plainText) == ["b", "a"])
    #expect(model.handle(.paste(plain: false)) == .pasteMany(model.picked, plain: false))

    _ = model.handle(.moveLeft)  // a plain move starts over
    #expect(model.picked.isEmpty)
    #expect(model.handle(.paste(plain: false)) == .paste(model.visibleItems[0], plain: false))
}

/// Edit from a card's menu opens the picked images together with the card that was clicked.
@MainActor @Test func editFromMenuOpensPickedImagesWithTheClickedOne() {
    let store = HistoryStore(items: [], blobs: InMemoryBlobStore())
    for i in 0..<3 { store.add(Screenshot.historyItem(png: Fx.png(width: 4 + i, height: 4), now: Fx.now.addingTimeInterval(Double(i)))!) }
    let model = PanelViewModel(store: store)
    let shots = model.visibleItems
    #expect(model.editAction(for: shots[2]) == .edit(shots[2]))  // nothing picked: just that one
    model.togglePick(0)
    model.togglePick(1)
    #expect(model.editAction(for: shots[2]) == .editMany([shots[0], shots[1], shots[2]]))
    #expect(model.editAction(for: shots[1]) == .editMany([shots[0], shots[1]]))
}
