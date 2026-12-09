import AppKit
import ApplicationServices
import Carbon.HIToolbox

public enum PasteResult: Equatable, Sendable { case pasted, copiedOnly, fileMissing, failed }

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
        // Recipe used by Maccy/Clipy: suppress the user's own key presses while posting,
        // and set ⌘ plus the "left command" device flag (0x08) some apps check.
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents], state: .eventSuppressionStateSuppressionInterval)
        let flags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x000008)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            event?.flags = flags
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
    /// Clears a secret from the clipboard after it has been pasted once.
    public var secretGuard: SecretPasteGuard?
    /// An item was put back on the clipboard / pasted into the front app (usage statistics).
    public var onWrite: ((ClipItem) -> Void)?
    public var onPaste: ((ClipItem) -> Void)?
    /// Pause between ⌘Vs when pasting several items, so the front app reads each before the next replaces it.
    public var pasteInterval: Duration = .milliseconds(250)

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
        if item.isSecret {  // so other clipboard tools and Universal Clipboard treat it as a password
            items.first?.setData(Data(), forType: NSPasteboard.PasteboardType(CaptureFilter.concealedType))
        }
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        if item.isSecret { secretGuard?.secretWasWritten() }
        onWrite?(item)
    }

    public func paste(_ item: ClipItem, plainText: Bool) async -> PasteResult {
        if item.missingFiles { return .fileMissing }
        do { try write(item, plainText: plainText) } catch { return .failed }
        store.touch(id: item.id)
        guard ax.isTrusted(prompt: false) else { return .copiedOnly }
        keys.sendCommandV()
        onPaste?(item)
        if item.isSecret, let secretGuard { Task { await secretGuard.didPaste() } }
        return .pasted
    }

    /// Several items in order: neighbouring texts are joined one per line into a single paste; images, files
    /// and secrets go one ⌘V each. Nothing presses Return in between, so a chat never sends half of it.
    public func paste(_ items: [ClipItem], plainText: Bool) async -> PasteResult {
        let items = items.filter { !$0.missingFiles }
        guard !items.isEmpty else { return .fileMissing }
        var groups: [[ClipItem]] = []
        for item in items {
            let joinable = !item.isSecret && (item.kind == .text || item.kind == .link) && item.plainText != nil
            if joinable, let last = groups.last?.last, !last.isSecret, last.kind == .text || last.kind == .link,
               last.plainText != nil {
                groups[groups.count - 1].append(item)
            } else {
                groups.append([item])
            }
        }
        for (n, group) in groups.enumerated() {
            if n > 0 { try? await Task.sleep(for: pasteInterval) }
            if group.count == 1 {
                let result = await paste(group[0], plainText: plainText)
                if result != .pasted { return result }
                continue
            }
            pasteboard.clearContents()
            let pbItem = NSPasteboardItem()
            pbItem.setString(group.compactMap(\.plainText).joined(separator: "\n"), forType: .string)
            pbItem.setData(Data(), forType: NSPasteboard.PasteboardType(CaptureFilter.ownMarkerType))
            pasteboard.writeObjects([pbItem])
            group.forEach { store.touch(id: $0.id); onWrite?($0) }
            guard ax.isTrusted(prompt: false) else { return .copiedOnly }
            keys.sendCommandV()
            group.forEach { onPaste?($0) }
        }
        return .pasted
    }
}
