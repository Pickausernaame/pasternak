import Foundation
import Observation

public enum PanelAction: Equatable, Sendable {
    case none, close, paste(ClipItem, plain: Bool), delete(UUID), toggleSecret(UUID), togglePin(UUID), edit(ClipItem)
    /// Several picked cards, in the order they were picked.
    case pasteMany([ClipItem], plain: Bool), editMany([ClipItem])
}

@Observable
@MainActor
public final class PanelViewModel {
    public var query = "" {
        didSet { if query != oldValue { selectedIndex = 0 } }
    }
    public private(set) var selectedIndex = 0
    /// Cards picked with ⇧ (click or ←/→), in pick order. Empty: Return uses the selected card.
    public private(set) var pickedIDs: [UUID] = []
    /// True while ⌥ is held: the selected secret card shows its value.
    public var isRevealing = false

    @ObservationIgnored private let store: HistoryStore

    public init(store: HistoryStore) { self.store = store }

    /// Hides items AI agents added (the user's own copies stay).
    public var hideAgentItems = false {
        didSet { if hideAgentItems != oldValue { selectedIndex = 0 } }
    }

    /// Something in history came from an AI agent, so the "Hide AI slop" filter is worth showing.
    public var hasAgentItems: Bool { store.items.contains { $0.source.fromAgent } }

    public var visibleItems: [ClipItem] {
        let items = store.search(query)
        return hideAgentItems ? items.filter { !$0.source.fromAgent } : items
    }

    public var selectedItem: ClipItem? {
        let items = visibleItems
        return items.indices.contains(selectedIndex) ? items[selectedIndex] : nil
    }

    public func select(_ index: Int) {
        selectedIndex = max(0, min(index, visibleItems.count - 1))
    }

    public var picked: [ClipItem] {
        let byID = Dictionary(store.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return pickedIDs.compactMap { byID[$0] }
    }

    public func clearPicks() { pickedIDs = [] }

    /// Edit from a card's menu: the picked images plus the clicked one (if it is an image and not picked yet).
    public func editAction(for clicked: ClipItem) -> PanelAction {
        var images = picked.filter { $0.kind == .image }
        if clicked.kind == .image, !images.contains(where: { $0.id == clicked.id }) { images.append(clicked) }
        if images.count > 1 { return .editMany(images) }
        return clicked.kind == .image ? .edit(clicked) : .none
    }

    /// ⇧-click: adds the card to the picks (or takes it out) and selects it.
    public func togglePick(_ index: Int) {
        let items = visibleItems
        guard items.indices.contains(index) else { return }
        if pickedIDs.isEmpty, let current = selectedItem, current.id != items[index].id { pickedIDs.append(current.id) }
        let id = items[index].id
        if let i = pickedIDs.firstIndex(of: id) { pickedIDs.remove(at: i) } else { pickedIDs.append(id) }
        selectedIndex = index
    }

    private func extend(by step: Int) {
        if pickedIDs.isEmpty, let current = selectedItem { pickedIDs.append(current.id) }
        select(selectedIndex + step)
        if let item = selectedItem, !pickedIDs.contains(item.id) { pickedIDs.append(item.id) }
    }

    /// Resets transient state each time the panel opens.
    public func reset() {
        query = ""
        selectedIndex = 0
        isRevealing = false
        pickedIDs = []
    }

    public func handle(_ command: PanelCommand) -> PanelAction {
        switch command {
        case .moveLeft:
            pickedIDs = []
            select(selectedIndex - 1)
        case .moveRight:
            pickedIDs = []
            select(selectedIndex + 1)
        case .extendLeft:
            extend(by: -1)
        case .extendRight:
            extend(by: 1)
        case .paste(let plain):
            let picks = picked
            if !picks.isEmpty { return .pasteMany(picks, plain: plain) }
            if let item = selectedItem { return .paste(item, plain: plain) }
        case .pasteIndex(let n):
            let items = visibleItems
            if items.indices.contains(n) { return .paste(items[n], plain: false) }
        case .deleteSelected:
            if let item = selectedItem { return .delete(item.id) }
        case .toggleSecret:
            if let item = selectedItem { return .toggleSecret(item.id) }
            return .none
        case .edit:
            let images = picked.filter { $0.kind == .image }
            if images.count > 1 { return .editMany(images) }
            if let item = images.first ?? selectedItem, item.kind == .image { return .edit(item) }
            return .none
        case .togglePin:
            if let item = selectedItem { return .togglePin(item.id) }
        case .escape:
            if !pickedIDs.isEmpty { pickedIDs = []; return .none }
            if query.isEmpty { return .close }
            query = ""
        case .typeText(let text):
            query += text
        case .backspace:
            if !query.isEmpty { query.removeLast() }
        }
        return .none
    }
}
