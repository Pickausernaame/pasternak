import AppKit

/// Lets a secret survive one paste: after the next ⌘V the system clipboard is cleared, as long as it still
/// holds that secret. The secret stays in Pasternak's history (masked), so it can be pasted again from there.
@MainActor
public final class SecretPasteGuard {
    public var isEnabled = true
    private let pasteboard: NSPasteboard
    private var armedChangeCount: Int?

    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    /// A secret just went onto the clipboard: copied in any app, or written by Pasternak.
    public func secretWasCopied() {
        armedChangeCount = isEnabled ? pasteboard.changeCount : nil
    }

    /// ⌘V was pressed. Waits for the target app to read the clipboard, then clears it if nothing new was copied.
    public func didPaste(after delay: Duration = .milliseconds(500)) async {
        guard let armed = armedChangeCount else { return }
        armedChangeCount = nil
        if delay > .zero { try? await Task.sleep(for: delay) }
        if isEnabled, pasteboard.changeCount == armed { pasteboard.clearContents() }
    }
}
