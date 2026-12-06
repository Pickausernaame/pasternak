import Foundation
import Observation

public enum PanelAction: Equatable, Sendable {
    case none, close, paste(ClipItem, plain: Bool), delete(UUID), toggleSecret(UUID), togglePin(UUID), edit(ClipItem)
}

@Observable
@MainActor
public final class PanelViewModel {
    public var query = "" {
        didSet { if query != oldValue { selectedIndex = 0 } }
    }
    public private(set) var selectedIndex = 0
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

    /// Resets transient state each time the panel opens.
    public func reset() {
        query = ""
        selectedIndex = 0
        isRevealing = false
    }

    public func handle(_ command: PanelCommand) -> PanelAction {
        switch command {
        case .moveLeft:
            select(selectedIndex - 1)
        case .moveRight:
            select(selectedIndex + 1)
        case .paste(let plain):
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
            if let item = selectedItem, item.kind == .image { return .edit(item) }
            return .none
        case .togglePin:
            if let item = selectedItem { return .togglePin(item.id) }
        case .escape:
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
