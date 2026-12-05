import AppKit
import ApplicationServices
import Carbon.HIToolbox

public enum PasteResult: Equatable, Sendable { case pasted, copiedOnly, fileMissing }

public protocol AccessibilityChecking {
    func isTrusted(prompt: Bool) -> Bool
}

public struct SystemAccessibility: AccessibilityChecking {
    public init() {}
    public func isTrusted(prompt: Bool) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}

public protocol KeystrokeSending {
    func sendCommandV()
}

public struct SystemKeystrokes: KeystrokeSending {
    public init() {}
    public func sendCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(kVK_ANSI_V)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cgSessionEventTap)
        }
    }
}

@MainActor
public final class Paster {
    private let pasteboard: NSPasteboard
    private let store: HistoryStore
    private let ax: AccessibilityChecking
    private let keys: KeystrokeSending

    public init(pasteboard: NSPasteboard = .general, store: HistoryStore,
                ax: AccessibilityChecking = SystemAccessibility(), keys: KeystrokeSending = SystemKeystrokes()) {
        self.pasteboard = pasteboard
        self.store = store
        self.ax = ax
        self.keys = keys
    }

    /// Puts the item on the pasteboard (all representations, or plain text only), tagged as our own write.
    public func write(_ item: ClipItem, plainText: Bool) throws {
        let reps = plainText
            ? item.representations.filter { $0.type == PBType.plainText }
            : item.representations
        var byIndex: [Int: NSPasteboardItem] = [:]
        for rep in reps {
            let pbItem = byIndex[rep.itemIndex] ?? NSPasteboardItem()
            pbItem.setData(try store.data(for: rep), forType: NSPasteboard.PasteboardType(rep.type))
            byIndex[rep.itemIndex] = pbItem
        }
        let items = byIndex.keys.sorted().compactMap { byIndex[$0] }
        items.first?.setData(Data(), forType: NSPasteboard.PasteboardType(CaptureFilter.ownMarkerType))
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
    }

    public func paste(_ item: ClipItem, plainText: Bool) async -> PasteResult {
        if item.missingFiles { return .fileMissing }
        do { try write(item, plainText: plainText) } catch { return .copiedOnly }
        guard ax.isTrusted(prompt: false) else { return .copiedOnly }
        try? await Task.sleep(for: .milliseconds(50))
        keys.sendCommandV()
        return .pasted
    }
}
