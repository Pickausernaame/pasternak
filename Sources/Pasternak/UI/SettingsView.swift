import AppKit
import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.soundOnCopy) private var soundOnCopy = false
    @AppStorage(Prefs.copySound) private var copySound = "Tink"
    @AppStorage(Prefs.soundOnPaste) private var soundOnPaste = false
    @AppStorage(Prefs.pasteSound) private var pasteSound = "Pop"
    @AppStorage(Prefs.confirmSecretReveal) private var confirmReveal = false
    @State private var ignored: [String] = UserDefaults.standard.stringArray(forKey: Prefs.ignoredApps) ?? []
    @State private var ignoredSelection: String?
    @AppStorage(Prefs.historyMaxItems) private var maxItems = 1000
    @AppStorage(Prefs.historyMaxDays) private var maxDays = 30
    @State private var launchAtLogin: Bool
    @State private var cliInstalled = CLIInstaller.isInstalled
    @State private var cliError: String?

    let setLaunchAtLogin: (Bool) -> Bool
    private let sounds = Prefs.systemSounds

    init(launchAtLogin: Bool, setLaunchAtLogin: @escaping (Bool) -> Bool) {
        _launchAtLogin = State(initialValue: launchAtLogin)
        self.setLaunchAtLogin = setLaunchAtLogin
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        if !setLaunchAtLogin(on) { launchAtLogin = !on }
                    }
            }
            Section("History") {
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
            Section("Sounds") {
                soundRow("Play sound on copy", isOn: $soundOnCopy, sound: $copySound)
                soundRow("Play sound on paste", isOn: $soundOnPaste, sound: $pasteSound)
                Text("Paste sound plays when Pasternak pastes (Return, ⌘1–9, double-click).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Secrets") {
                Toggle("Ask with Touch ID before scripts read a secret", isOn: $confirmReveal)
                Text("Applies to `pasternak get`. AI clients only ever see masked secrets, like sk-*****Xy.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("AI (MCP)") {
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
                copyRow("Other clients (mcpServers JSON)", CLIInstaller.jsonConfig)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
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
        UserDefaults.standard.set(ignored, forKey: Prefs.ignoredApps)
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

    init(launchAtLogin: @escaping () -> Bool, setLaunchAtLogin: @escaping (Bool) -> Bool) {
        self.launchAtLogin = launchAtLogin
        self.setLaunchAtLogin = setLaunchAtLogin
    }

    func show() {
        if window == nil {
            let view = SettingsView(launchAtLogin: launchAtLogin(), setLaunchAtLogin: setLaunchAtLogin)
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "Pasternak Settings"
            w.styleMask = [.titled, .closable]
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
