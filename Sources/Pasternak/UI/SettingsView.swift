import AppKit
import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.soundOnCopy) private var soundOnCopy = false
    @AppStorage(Prefs.copySound) private var copySound = "Tink"
    @AppStorage(Prefs.soundOnPaste) private var soundOnPaste = false
    @AppStorage(Prefs.pasteSound) private var pasteSound = "Pop"
    @AppStorage(Prefs.confirmSecretReveal) private var confirmReveal = false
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
