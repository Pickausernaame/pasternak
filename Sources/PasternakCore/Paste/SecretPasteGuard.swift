import AppKit

/// How long a secret may stay on the system clipboard. History always keeps it (masked), so it can be
/// pasted again from Pasternak.
public enum SecretClipboardMode: String, CaseIterable, Sendable {
    /// Until something else is copied, as on any Mac.
    case keep
    /// Cleared after the next ⌘V.
    case afterOnePaste
    /// Secrets Pasternak detects are taken off the clipboard as soon as they are copied; paste them from
    /// Pasternak (then they last one paste). Password managers' own copies are left to the password manager.
    case removeRightAway
}

@MainActor
public final class SecretPasteGuard {
    public var mode: SecretClipboardMode = .afterOnePaste
    private let pasteboard: NSPasteboard
    private var armedChangeCount: Int?

    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    /// A secret was copied in another app and just stored in history.
    public func secretWasCaptured(reason: SecretReason?) {
        if mode == .removeRightAway, case .detected = reason {
            armedChangeCount = nil
            pasteboard.clearContents()
            return
        }
        arm()
    }

    /// Pasternak itself put a secret on the clipboard (pasting or copying it from history).
    public func secretWasWritten() { arm() }

    /// ⌘V was pressed. Waits for the target app to read the clipboard, then clears it if nothing new was copied.
    public func didPaste(after delay: Duration = .milliseconds(500)) async {
        guard let armed = armedChangeCount else { return }
        armedChangeCount = nil
        if delay > .zero { try? await Task.sleep(for: delay) }
        if mode != .keep, pasteboard.changeCount == armed { pasteboard.clearContents() }
    }

    private func arm() {
        armedChangeCount = mode == .keep ? nil : pasteboard.changeCount
    }
}
