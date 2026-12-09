import AppKit
import PasternakCore
import SwiftUI

struct SettingsView: View {
    enum Pane: String, CaseIterable {
        case general = "General", shortcuts = "Shortcuts", screenshots = "Screenshots", history = "History", secrets = "Secrets", stats = "Stats", ai = "AI"
        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .shortcuts: "keyboard"
            case .screenshots: "macwindow"
            case .history: "clock.arrow.circlepath"
            case .secrets: "lock"
            case .stats: "chart.bar"
            case .ai: "sparkles"
            }
        }
    }

    let pane: Pane
    @AppStorage(Prefs.soundOnCopy) private var soundOnCopy = false
    @AppStorage(Prefs.allowAgentScreenshots) private var allowAgentScreenshots = false
    @AppStorage(Prefs.copySound) private var copySound = "Tink"
    @AppStorage(Prefs.soundOnPaste) private var soundOnPaste = false
    @AppStorage(Prefs.pasteSound) private var pasteSound = "Pop"
    @AppStorage(Prefs.confirmSecretReveal) private var confirmReveal = false
    @AppStorage(Prefs.secretClipboardMode) private var secretMode = SecretClipboardMode.afterOnePaste.rawValue
    @State private var ignored: [String]
    @State private var ignoredSelection: String?
    @AppStorage(Prefs.historyMaxItems) private var maxItems = 1000
    @AppStorage(Prefs.historyMaxDays) private var maxDays = 30
    @State private var launchAtLogin: Bool
    @State private var cliInstalled: Bool
    @State private var cliError: String?

    let setLaunchAtLogin: (Bool) -> Bool
    let stats: StatsRecorder?
    let updates: Updates?
    @State private var autoUpdate = false
    private let defaults: UserDefaults
    private let sounds = Prefs.systemSounds

    /// `defaults` and `cliInstalled` are only overridden for README images (pair `defaults` with `.defaultAppStorage`).
    init(pane: Pane, launchAtLogin: Bool, setLaunchAtLogin: @escaping (Bool) -> Bool, stats: StatsRecorder? = nil,
         updates: Updates? = nil, defaults: UserDefaults = .standard, cliInstalled: Bool = CLIInstaller.isInstalled) {
        self.pane = pane
        self.stats = stats
        self.updates = updates
        _autoUpdate = State(initialValue: updates?.automaticallyChecks ?? false)
        _launchAtLogin = State(initialValue: launchAtLogin)
        self.setLaunchAtLogin = setLaunchAtLogin
        self.defaults = defaults
        _ignored = State(initialValue: defaults.stringArray(forKey: Prefs.ignoredApps) ?? [])
        _cliInstalled = State(initialValue: cliInstalled)
    }

    var body: some View {
        Form {
            switch pane {
            case .general: general
            case .shortcuts: ShortcutsSection()
            case .screenshots: WindowBackdropSection()
            case .history: history
            case .secrets: secrets
            case .stats: StatsPane(recorder: stats)
            case .ai: ai
            }
        }
        .formStyle(.grouped)
        // Short panes fit their content; long ones (Stats) stop at 600 pt and scroll instead of
        // growing past the screen. The flexible frame clamps the Form's ideal height.
        .frame(width: 500)
        .frame(maxHeight: 600)
    }

    @ViewBuilder private var general: some View {
            Section {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        if !setLaunchAtLogin(on) { launchAtLogin = !on }
                    }
            }
            if let updates {
                Section("Updates") {
                    Toggle("Check for updates automatically", isOn: $autoUpdate)
                        .onChange(of: autoUpdate) { _, on in updates.automaticallyChecks = on }
                    HStack {
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Check Now") { updates.checkNow() }
                    }
                    Text("Once a day Pasternak downloads a small list of releases from pasternak.app; nothing about you or your clipboard is sent. Updates are signed and verified before they install.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Sounds") {
                soundRow("Play sound on copy", isOn: $soundOnCopy, sound: $copySound)
                soundRow("Play sound on paste", isOn: $soundOnPaste, sound: $pasteSound)
                Text("Paste sound plays when Pasternak pastes (Return, ⌘1–9, double-click).")
                    .font(.caption).foregroundStyle(.secondary)
            }
    }

    @ViewBuilder private var history: some View {
            Section("Limits") {
                Picker("Keep up to", selection: $maxItems) {
                    ForEach([200, 500, 1000, 2000, 5000, 10000], id: \.self) { Text("\($0) items").tag($0) }
                    Text("Unlimited").tag(0)
                }
                Picker("Delete items older than", selection: $maxDays) {
                    Text("1 day").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                    Text("Never").tag(0)
                }
                Text("Pinned items are always kept.").font(.caption).foregroundStyle(.secondary)
            }
            .onChange(of: maxItems) { NotificationCenter.default.post(name: .historyLimitsChanged, object: nil) }
            .onChange(of: maxDays) { NotificationCenter.default.post(name: .historyLimitsChanged, object: nil) }
            Section("Ignored Apps") {
                List(selection: $ignoredSelection) {
                    ForEach(ignored, id: \.self) { id in
                        HStack {
                            Image(nsImage: AppIcons.icon(for: id)).resizable().frame(width: 16, height: 16)
                            Text(Self.appName(id))
                        }
                    }
                }
                .frame(minHeight: 70)
                HStack {
                    Button { addIgnoredApp() } label: { Image(systemName: "plus") }
                    Button { removeIgnoredApp() } label: { Image(systemName: "minus") }
                        .disabled(ignoredSelection == nil)
                    Spacer()
                    Text("Nothing copied in these apps is saved.").font(.caption).foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }
    }

    @ViewBuilder private var secrets: some View {
            Section {
                Picker("Secrets on the clipboard", selection: $secretMode) {
                    Text("Keep until something else is copied").tag(SecretClipboardMode.keep.rawValue)
                    Text("Clear after one paste").tag(SecretClipboardMode.afterOnePaste.rawValue)
                    Text("Remove right away").tag(SecretClipboardMode.removeRightAway.rawValue)
                }
                Text(secretModeHelp).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Ask with Touch ID before scripts read a secret", isOn: $confirmReveal)
                Text("Applies to `pasternak get`. AI clients only ever see masked secrets, like sk-*****Xy.")
                    .font(.caption).foregroundStyle(.secondary)
            }
    }

    @ViewBuilder private var ai: some View {
            Section("MCP server") {
                HStack {
                    Label(cliInstalled ? "Command line tool installed" : "Command line tool not installed",
                          systemImage: cliInstalled ? "checkmark.circle.fill" : "circle")
                    Spacer()
                    Button(cliInstalled ? "Reinstall" : "Install Command Line Tool") {
                        do { try CLIInstaller.install(); cliInstalled = true; cliError = nil }
                        catch { cliError = error.localizedDescription }
                    }
                }
                if let cliError { Text(cliError).font(.caption).foregroundStyle(.red) }
                copyRow("Claude Code", CLIInstaller.claudeCommand)
                copyRow("Codex (CLI, IDE and ChatGPT for Mac)", CLIInstaller.codexCommand)
                copyRow("Other clients (mcpServers JSON)", CLIInstaller.jsonConfig)
            }
            Section {
                Toggle("Let AI agents take screenshots and recordings", isOn: $allowAgentScreenshots)
                Text("Agents can always see and annotate images already in your history (except ones with secrets). Taking a new screenshot or recording needs this switch; you'll see the usual thumbnail (and the red outline with a Stop button while recording), and ignored apps are never captured.")
                    .font(.caption).foregroundStyle(.secondary)
            }
    }

    private var secretModeHelp: String {
        switch SecretClipboardMode(rawValue: secretMode) ?? .afterOnePaste {
        case .keep:
            "Secrets stay on the clipboard like anything else. History keeps them masked."
        case .afterOnePaste:
            "After ⌘V the clipboard is emptied. The secret stays in history, masked, so you can paste it again from there. Pasting from the Edit menu isn't detected."
        case .removeRightAway:
            "Tokens and keys Pasternak recognizes are taken off the clipboard as soon as you copy them; paste them from Pasternak, after which they last one paste. Passwords copied from a password manager are left to it."
        }
    }

    private func soundRow(_ title: String, isOn: Binding<Bool>, sound: Binding<String>) -> some View {
        HStack {
            Toggle(title, isOn: isOn)
            Spacer()
            Picker("", selection: sound) {
                ForEach(sounds, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .frame(width: 130)
            .disabled(!isOn.wrappedValue)
            Button { Prefs.play(sound.wrappedValue) } label: { Image(systemName: "play.fill") }
                .buttonStyle(.borderless)
        }
    }

    private func copyRow(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .top) {
                Text(text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless)
            }
        }
    }

    private func addIgnoredApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !ignored.contains(id) { ignored.append(id) }
        }
        saveIgnored()
    }

    private func removeIgnoredApp() {
        ignored.removeAll { $0 == ignoredSelection }
        ignoredSelection = nil
        saveIgnored()
    }

    private func saveIgnored() {
        defaults.set(ignored, forKey: Prefs.ignoredApps)
        NotificationCenter.default.post(name: .ignoredAppsChanged, object: nil)
    }

    static func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let launchAtLogin: () -> Bool
    private let setLaunchAtLogin: (Bool) -> Bool
    private let stats: StatsRecorder
    private let updates: Updates

    init(stats: StatsRecorder, updates: Updates, launchAtLogin: @escaping () -> Bool, setLaunchAtLogin: @escaping (Bool) -> Bool) {
        self.stats = stats
        self.updates = updates
        self.launchAtLogin = launchAtLogin
        self.setLaunchAtLogin = setLaunchAtLogin
    }

    func show() {
        if window == nil {
            // Native preferences layout: one toolbar tab per pane; the window resizes to each pane.
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            for pane in SettingsView.Pane.allCases {
                let view = SettingsView(pane: pane, launchAtLogin: launchAtLogin(), setLaunchAtLogin: setLaunchAtLogin,
                                        stats: stats, updates: updates)
                let host = NSHostingController(rootView: view)
                host.sizingOptions = .preferredContentSize
                let item = NSTabViewItem(viewController: host)
                item.label = pane.rawValue
                item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.rawValue)
                tabs.addTabViewItem(item)
            }
            let w = NSWindow(contentViewController: tabs)
            w.title = "Pasternak Settings"
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

extension Notification.Name {
    static let ignoredAppsChanged = Notification.Name("PasternakIgnoredAppsChanged")
    static let historyLimitsChanged = Notification.Name("PasternakHistoryLimitsChanged")
}
