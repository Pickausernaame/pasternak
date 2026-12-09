import AppKit
import Carbon.HIToolbox
import LocalAuthentication
import OSLog
import PasternakCore
import ServiceManagement

let log = Logger(subsystem: "local.pasternak.app", category: "app")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: HistoryStore!
    private var saver: HistorySaver?
    private var monitor: ClipboardMonitor!
    private var paster: Paster!
    private let secretGuard = SecretPasteGuard()
    private var pasteKeyMonitor: Any?
    private var stats: StatsRecorder!
    private let updates = Updates()
    private var panel: PanelController!
    private var hotKeys: [HotKey] = []
    private var screenshots: ScreenshotController!
    private var statusItem: NSStatusItem!
    private var saveTask: Task<Void, Never>?
    private var socketServer: SocketServer?
    private var settings: SettingsWindowController!
    private var didRescan = false

    private var historyFile: HistoryFile {
        HistoryFile(items: store.items, secretOverrides: store.secretOverrides, didRescan: didRescan)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        log.notice("Launch: start")
        Prefs.register()
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pasternak", isDirectory: true)
        let keys = CachedKeyProvider(KeychainKeyProvider())
        let persistence = EncryptedPersistence(directory: dir, keys: keys)
        let blobs = EncryptedBlobStore(directory: dir, keys: keys)

        var initial = HistoryFile(items: [])
        var canSave = true
        log.notice("Launch: loading history")
        let loaded = persistence.load()
        log.notice("Launch: load result \(String(describing: loaded).prefix(40), privacy: .public)")
        switch loaded {
        case .loaded(let file): initial = file
        case .empty: break
        case .recoveredFromCorruption(let movedTo):
            log.error("History unreadable, moved to \(movedTo.path, privacy: .public)")
            alert("History could not be read and was moved aside. Starting fresh.")
        case .keyUnavailable:
            canSave = false
            alert("Pasternak couldn't access its encryption key in Keychain. History won't be saved this session. Quit and reopen Pasternak, then allow Keychain access.")
        }
        if canSave {
            blobs.removeAll(except: Set(initial.items.flatMap(\.representations).compactMap(\.blobID)))
            saver = HistorySaver(persistence: persistence) { error in
                log.error("Save failed: \(error, privacy: .public)")
            }
        }

        stats = StatsRecorder(file: canSave ? StatsPersistence(directory: dir, keys: keys) : nil)
        store = HistoryStore(items: initial.items, secretOverrides: initial.secretOverrides, blobs: blobs,
                             maxItems: Prefs.maxItems, maxAge: Prefs.maxAge)
        store.prune()
        if !initial.didRescan { store.rescanForSecrets() }
        didRescan = true
        store.onChange = { [weak self] in self?.scheduleSave() }

        monitor = ClipboardMonitor(reader: SystemPasteboardReader(), apps: SystemFrontmostApp(), store: store)
        monitor.filter.ignoredBundleIDs = Prefs.ignoredBundleIDs
        NotificationCenter.default.addObserver(forName: .ignoredAppsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.monitor.filter.ignoredBundleIDs = Prefs.ignoredBundleIDs }
        }
        monitor.onCapture = { [weak self] item in
            Prefs.playIfEnabled(toggle: Prefs.soundOnCopy, sound: Prefs.copySound)
            if item.isSecret { self?.secretCaptured(item) }
            self?.stats.copied(item)
            self?.recognizePendingImages()
        }
        recognizePendingImages()  // images saved before OCR existed
        NotificationCenter.default.addObserver(forName: .historyLimitsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let store = self?.store else { return }
                store.maxItems = Prefs.maxItems
                store.maxAge = Prefs.maxAge
                store.prune()
            }
        }
        screenshots = ScreenshotController(store: store) { [weak self] in self?.recognizePendingImages() }
        monitor.start()

        paster = Paster(store: store)
        secretGuard.mode = Prefs.secretMode
        paster.secretGuard = secretGuard
        paster.onWrite = { [weak self] item in self?.stats.restored(item) }
        paster.onPaste = { [weak self] item in self?.stats.pasted(source: StatsRecorder.name(of: item.source)) }
        watchPasteKey()
        settings = SettingsWindowController(
            stats: stats, updates: updates,
            launchAtLogin: { SMAppService.mainApp.status == .enabled },
            setLaunchAtLogin: { [weak self] on in self?.setLaunchAtLogin(on) ?? false })
        let ai = AIService(store: store, writeToPasteboard: { text in
            let pb = NSPasteboard.general
            pb.clearContents()
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            item.setData(Data(), forType: NSPasteboard.PasteboardType(CaptureFilter.ownMarkerType))
            pb.writeObjects([item])
        }, authorizeReveal: { item in await Self.authorizeReveal(item) })
        ai.imageTools = screenshots
        ai.usageStats = { [weak self] days in
            guard let stats = self?.stats, stats.isEnabled else { return nil }
            return stats.summary(days: days)
        }
        socketServer = SocketServer(service: ai)
        socketServer?.start()
        panel = PanelController(store: store, paster: paster, menu: makeMenuActions())
        panel.onImage = { [weak self] action, png in
            switch action {
            case .edit: self?.screenshots?.openEditor(png: png)
            case .save: self?.screenshots?.save(png: png)
            case .pinToScreen: self?.screenshots?.pin(png: png)
            }
        }
        panel.onEditImages = { [weak self] pngs in self?.screenshots?.openEditor(pngs: pngs) }
        registerHotKeys()
        NotificationCenter.default.addObserver(forName: .shortcutsChanged, object: nil, queue: .main) { [weak self] note in
            // Settings suspends the shortcuts while it records a new one, so the old one can be typed too.
            let suspend = note.userInfo?["suspend"] as? Bool == true
            MainActor.assumeIsolated {
                if suspend { self?.unregisterHotKeys() } else { self?.registerHotKeys() }
            }
        }

        log.notice("Launch: hotkey done, status item next")
        setUpStatusItem()
        welcomeOnce()
        promptForAccessibilityOnce()
    }

    // MARK: Shortcuts

    private func registerHotKeys() {
        unregisterHotKeys()
        let store = ShortcutStore()
        hotKeys = ShortcutAction.allCases.compactMap { action in
            store.shortcut(for: action).map { s in
                HotKey(keyCode: Int(s.keyCode), modifiers: Self.carbonModifiers(s.modifiers)) { [weak self] in
                    self?.perform(action)
                }
            }
        }
    }

    private func unregisterHotKeys() {
        hotKeys.forEach { $0.unregister() }
        hotKeys = []
    }

    private func perform(_ action: ShortcutAction) {
        switch action {
        case .openPanel: panel.toggle()
        case .captureWindow: screenshots?.start(.window)
        case .captureScreen: screenshots?.start(.fullScreen)
        case .captureArea: screenshots?.start(.area)
        case .recordScreen: screenshots?.start(.recording)
        case .captureScrolling: screenshots?.start(.scrolling)
        }
    }

    private static func carbonModifiers(_ m: Shortcut.Modifiers) -> Int {
        (m.contains(.command) ? cmdKey : 0) | (m.contains(.shift) ? shiftKey : 0)
            | (m.contains(.option) ? optionKey : 0) | (m.contains(.control) ? controlKey : 0)
    }

    /// A menu item that shows the action's current shortcut (none if the user turned it off).
    private func menuItem(_ title: String, _ action: ShortcutAction, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        if let s = ShortcutStore().shortcut(for: action) {
            item.keyEquivalent = s.key.lowercased()
            var mask: NSEvent.ModifierFlags = []
            if s.modifiers.contains(.command) { mask.insert(.command) }
            if s.modifiers.contains(.shift) { mask.insert(.shift) }
            if s.modifiers.contains(.option) { mask.insert(.option) }
            if s.modifiers.contains(.control) { mask.insert(.control) }
            item.keyEquivalentModifierMask = mask
        }
        return item
    }

    /// Opening Pasternak again (Finder, Spotlight, Launchpad) while it runs shows the panel:
    /// a menu-bar app has no window, so otherwise nothing visible would happen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.show()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitSender = quitEventSender()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        relaunchIfQuitBySystemSettings()
        saveTask?.cancel()
        saver?.saveAndWait(historyFile)
        stats.saveNow()
    }

    /// System Settings' "Quit & Reopen" (after granting a permission) only quits a menu-bar app and
    /// never reopens it. If the quit came from System Settings, start a fresh copy once this one has exited.
    private var quitSender: String?

    private func quitEventSender() -> String? {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value
        else { return nil }
        return NSRunningApplication(processIdentifier: pid_t(pid))?.bundleIdentifier ?? "pid \(pid)"
    }

    private func relaunchIfQuitBySystemSettings() {
        log.notice("Quit requested by \(self.quitSender ?? "Pasternak itself", privacy: .public)")
        guard let sender = quitSender,
              sender.hasPrefix("com.apple.systempreferences") || sender.hasPrefix("com.apple.settings")
        else { return }
        log.notice("Quit by System Settings (\(sender, privacy: .public)), relaunching")
        let sh = Process()
        sh.executableURL = URL(fileURLWithPath: "/bin/sh")
        sh.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                        Bundle.main.bundlePath]
        try? sh.run()
    }

    // MARK: Saving

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.saver?.save(self.historyFile)
        }
    }

    // MARK: Menu

    private func makeMenuActions() -> MenuActions {
        MenuActions(
            isPaused: { [weak self] in self?.monitor.isPaused ?? false },
            togglePause: { [weak self] in self?.togglePause() },
            clearHistory: { [weak self] in self?.confirmClear() },
            openSettings: { [weak self] in self?.panel.hide(); self?.settings.show() },
            quit: { NSApp.terminate(nil) }
        )
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Self.menuBarIcon()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func togglePause() { monitor.isPaused.toggle() }

    // MARK: Secrets survive one paste

    private func secretCaptured(_ item: ClipItem) {
        secretGuard.mode = Prefs.secretMode
        secretGuard.secretWasCaptured(reason: item.secretReason)
    }

    /// Sees ⌘V in other apps (needs Accessibility; without it secrets simply stay on the clipboard).
    /// Key code 9 is V on QWERTY and on Cyrillic layouts; the character covers layouts like Dvorak.
    private func watchPasteKey() {
        pasteKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.modifierFlags.contains(.command),
                  event.keyCode == UInt16(kVK_ANSI_V) || event.charactersIgnoringModifiers?.lowercased() == "v" else { return }
            // Pasternak's own ⌘V (pasting from the panel) is counted by `paster.onPaste`.
            let ownEvent = event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid())
            MainActor.assumeIsolated {
                guard let self else { return }
                if !ownEvent { self.stats.pasted() }
                self.secretGuard.mode = Prefs.secretMode
                Task { await self.secretGuard.didPaste() }
            }
        }
    }

    private func confirmClear() {
        let a = NSAlert()
        a.messageText = "Clear all clipboard history?"
        a.informativeText = "This can't be undone."
        a.addButton(withTitle: "Clear")
        a.addButton(withTitle: "Cancel")
        a.buttons.first?.hasDestructiveAction = true
        NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn { store.clear() }
    }

    private var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    private func toggleLaunchAtLogin() { _ = setLaunchAtLogin(!launchAtLogin) }

    @discardableResult
    private func setLaunchAtLogin(_ on: Bool) -> Bool {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return true
        } catch {
            alert("Couldn't change Launch at Login: \(error.localizedDescription)")
            return false
        }
    }

    /// Template glyph from the bundle; falls back to an SF Symbol when run outside the .app.
    private static func menuBarIcon() -> NSImage? {
        if let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"),
           let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: 18, height: 18)
            image.isTemplate = true
            image.accessibilityDescription = "Pasternak"
            return image
        }
        return NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: "Pasternak")
    }

    private var isRecognizing = false

    /// OCR for images that have no recognized text yet, one at a time, off the main thread.
    private func recognizePendingImages() {
        guard !isRecognizing,
              let item = store.items.first(where: { $0.kind == .image && $0.ocrText == nil }) else { return }
        guard let rep = item.representations.first(where: { $0.type == PBType.png }) ?? item.representations.first,
              let data = try? store.data(for: rep) else {
            store.setRecognizedText(id: item.id, "")  // unreadable: don't retry forever
            return recognizePendingImages()
        }
        isRecognizing = true
        Task.detached(priority: .utility) {
            let text = TextRecognizer.recognize(data)
            await MainActor.run { [weak self] in
                guard let self else { return }
                store.setRecognizedText(id: item.id, text)
                isRecognizing = false
                recognizePendingImages()
            }
        }
    }

    /// Called for `pasternak get` on a secret. Asks Touch ID only if enabled in Settings.
    private static func authorizeReveal(_ item: ClipItem) async -> Bool {
        log.notice("Secret \(item.shortID, privacy: .public) requested by a script")
        guard Prefs.bool(Prefs.confirmSecretReveal) else { return true }
        let context = LAContext()
        let reason = "allow a script to use the secret \(SecretDetector.mask(item.plainText ?? "", reason: item.secretReason))"
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    // MARK: Permissions

    /// First launch: a menu-bar app has no window or Dock icon, so say where it is and how to open it.
    private func welcomeOnce() {
        let key = "didShowWelcome"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let open = ShortcutStore().shortcut(for: .openPanel).map { "Press \($0.display) anywhere to open" } ?? "Open"
        let a = NSAlert()
        a.messageText = "Pasternak is running"
        a.informativeText = """
            \(open) your clipboard history. It fills up as you copy.

            Pasternak has no window or Dock icon: it lives in the menu bar, where you'll find Settings and Quit. \
            Opening Pasternak again from Applications also shows your history.
            """
        a.addButton(withTitle: "Got It")
        NSApp.activate()
        a.runModal()
    }

    private func promptForAccessibilityOnce() {
        let key = "didPromptAccessibility"
        guard !UserDefaults.standard.bool(forKey: key), !SystemAccessibility().isTrusted(prompt: false) else { return }
        UserDefaults.standard.set(true, forKey: key)
        alert("Pasternak needs Accessibility access to paste into other apps. You can grant it in System Settings › Privacy & Security › Accessibility.")
        _ = SystemAccessibility().isTrusted(prompt: true)
    }

    private func alert(_ text: String) {
        let a = NSAlert()
        a.messageText = text
        NSApp.activate()
        a.runModal()
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = menuItem("Open Pasternak", .openPanel, #selector(openPanel))
        let pause = NSMenuItem(title: "Pause Capturing", action: #selector(pauseClicked), keyEquivalent: "")
        pause.state = monitor.isPaused ? .on : .off
        let login = NSMenuItem(title: "Launch at Login", action: #selector(loginClicked), keyEquivalent: "")
        login.state = launchAtLogin ? .on : .off
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(settingsClicked), keyEquivalent: ",")
        let updateItem = NSMenuItem(title: updates.pendingVersion.map { "Update to \($0)…" } ?? "Check for Updates…",
                                    action: #selector(updatesClicked), keyEquivalent: "")
        let shotItems = [menuItem("Capture Window", .captureWindow, #selector(captureWindow)),
                         menuItem("Capture Screen", .captureScreen, #selector(captureScreen)),
                         menuItem("Capture Area", .captureArea, #selector(captureArea)),
                         menuItem(screenshots?.isRecording == true ? "Stop Recording" : "Record Screen", .recordScreen,
                                  #selector(recordScreen)),
                         menuItem("Capture Scrolling Window", .captureScrolling, #selector(captureScrolling))]
        for item in [open, .separator()] + shotItems + [.separator(), pause,
                     NSMenuItem(title: "Clear History…", action: #selector(clearClicked), keyEquivalent: ""),
                     login, settingsItem, updateItem, .separator(),
                     NSMenuItem(title: "Quit Pasternak", action: #selector(quitClicked), keyEquivalent: "q")] {
            item.target = self
            menu.addItem(item)
        }
    }

    @objc private func openPanel() { panel.show() }
    @objc private func captureArea() { screenshots?.start(.area) }
    @objc private func captureWindow() { screenshots?.start(.window) }
    @objc private func captureScreen() { screenshots?.start(.fullScreen) }
    @objc private func captureScrolling() { screenshots?.start(.scrolling) }
    @objc private func recordScreen() { screenshots?.start(.recording) }
    @objc private func pauseClicked() { togglePause() }
    @objc private func clearClicked() { confirmClear() }
    @objc private func loginClicked() { toggleLaunchAtLogin() }
    @objc private func quitClicked() { NSApp.terminate(nil) }
    @objc private func settingsClicked() { settings.show() }
    @objc private func updatesClicked() { updates.checkNow() }
}
