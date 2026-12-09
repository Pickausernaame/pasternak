import AppKit
import PasternakCore
import SwiftUI

/// What can be done with an image card besides pasting it.
enum ImageAction { case edit, save, pinToScreen }

struct MenuActions {
    var isPaused: () -> Bool
    var togglePause: () -> Void
    var clearHistory: () -> Void
    var openSettings: () -> Void
    var quit: () -> Void
}

/// A borderless panel that can take keyboard focus without activating Pasternak,
/// so the previously active app stays frontmost and receives the paste.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController {
    var onImage: ((ImageAction, Data) -> Void)?
    /// Several image cards at once, opened in one editor.
    var onEditImages: (([Data]) -> Void)?
    static let height: CGFloat = 276
    static let margin: CGFloat = 12

    private let store: HistoryStore
    private let paster: Paster
    private let model: PanelViewModel
    private let panel: KeyablePanel
    private var keyMonitor: Any?
    private var flagsMonitor: Any?

    init(store: HistoryStore, paster: Paster, menu: MenuActions) {
        self.store = store
        self.paster = paster
        model = PanelViewModel(store: store)
        model.hideAgentItems = Prefs.bool(Prefs.hideAgentItems)
        panel = KeyablePanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                             backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.auxiliary, .stationary, .moveToActiveSpace, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false

        let root = RibbonView(model: model, menu: menu,
                              onPaste: { [weak self] item, plain in self?.perform(.paste(item, plain: plain)) },
                              onImage: { [weak self] item, action in
                                  guard let self else { return }
                                  if action == .edit { self.perform(self.model.editAction(for: item)) } else { self.imageAction(action, item) }
                              },
                              onTogglePin: { [weak self] item in self?.perform(.togglePin(item.id)) },
                              onMoveToTop: { [weak self] item in self?.store.touch(id: item.id) })
        panel.contentView = NSHostingView(rootView: root)

        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() { isVisible ? hide() : show() }

    func show() {
        model.reset()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrame(NSRect(x: area.minX + Self.margin, y: area.minY + Self.margin,
                              width: area.width - 2 * Self.margin, height: Self.height), display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        log.notice("Panel shown frame=\(NSStringFromRect(self.panel.frame), privacy: .public) visible=\(self.panel.isVisible, privacy: .public) key=\(self.panel.isKeyWindow, privacy: .public) items=\(self.model.visibleItems.count, privacy: .public)")
        installKeyMonitor()
    }

    private func imagePNG(_ item: ClipItem) -> Data? {
        item.representations.first(where: { $0.type == PBType.png }).flatMap { try? store.data(for: $0) }
    }

    private func imageAction(_ action: ImageAction, _ item: ClipItem) {
        guard let png = imagePNG(item) else { return NSSound.beep() }
        hide()
        onImage?(action, png)
    }

    func hide() {
        if panel.isVisible { log.notice("Panel hidden") }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        keyMonitor = nil
        flagsMonitor = nil
        panel.orderOut(nil)
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.model.isRevealing = event.modifierFlags.contains(.option)
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            let flags = event.modifierFlags
            let input = KeyInput(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers ?? "",
                                 command: flags.contains(.command), shift: flags.contains(.shift),
                                 control: flags.contains(.control), option: flags.contains(.option))
            // Plain typing uses the translated characters (respects the active layout, e.g. Russian).
            var resolved = input
            if !input.command { resolved.characters = event.characters ?? "" }
            guard let command = PanelKeymap.command(for: resolved) else { return event }
            self.perform(self.model.handle(command))
            return nil
        }
    }

    private func perform(_ action: PanelAction) {
        switch action {
        case .none:
            break
        case .close:
            hide()
        case .delete(let id):
            store.delete(id: id)
            model.select(model.selectedIndex)
        case .edit(let item):
            imageAction(.edit, item)
        case .editMany(let items):
            let pngs = items.compactMap(imagePNG)
            guard !pngs.isEmpty else { NSSound.beep(); return }
            hide()
            onEditImages?(pngs)
        case .pasteMany(let items, let plain):
            hide()
            Task {
                switch await paster.paste(items, plainText: plain) {
                case .copiedOnly:
                    Prefs.playIfEnabled(toggle: Prefs.soundOnPaste, sound: Prefs.pasteSound)
                    showAccessibilityHintOnce()
                case .failed, .fileMissing: NSSound.beep()
                case .pasted: Prefs.playIfEnabled(toggle: Prefs.soundOnPaste, sound: Prefs.pasteSound)
                }
            }
        case .togglePin(let id):
            if let item = store.items.first(where: { $0.id == id }) { store.setPinned(id: id, !item.isPinned) }
        case .toggleSecret(let id):
            if let item = store.items.first(where: { $0.id == id }) { store.setSecret(id: id, !item.isSecret) }
        case .paste(let item, let plain):
            if item.missingFiles { NSSound.beep(); return }
            hide()
            Task {
                switch await paster.paste(item, plainText: plain) {
                case .copiedOnly:
                    Prefs.playIfEnabled(toggle: Prefs.soundOnPaste, sound: Prefs.pasteSound)
                    showAccessibilityHintOnce()
                case .failed, .fileMissing: NSSound.beep()
                case .pasted: Prefs.playIfEnabled(toggle: Prefs.soundOnPaste, sound: Prefs.pasteSound)
                }
            }
        }
    }

    private var didShowAccessibilityHint = false

    /// Shown once per session; afterwards focus goes back to the app the user was in.
    private func showAccessibilityHintOnce() {
        guard !didShowAccessibilityHint else { return }
        didShowAccessibilityHint = true
        let previous = NSWorkspace.shared.frontmostApplication
        defer { previous?.activate() }
        let alert = NSAlert()
        alert.messageText = "Copied. Grant Accessibility to paste automatically."
        alert.informativeText = "System Settings › Privacy & Security › Accessibility › Pasternak."
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Later")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
