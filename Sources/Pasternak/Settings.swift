import AppKit
import PasternakCore

/// User preferences (UserDefaults keys shared with SettingsView's @AppStorage).
enum Prefs {
    static let soundOnCopy = "soundOnCopy"
    static let copySound = "copySound"
    static let soundOnPaste = "soundOnPaste"
    static let pasteSound = "pasteSound"
    static let confirmSecretReveal = "confirmSecretReveal"
    static let ignoredApps = "ignoredApps"  // [bundle id]
    static let historyMaxItems = "historyMaxItems"  // 0 = unlimited
    static let historyMaxDays = "historyMaxDays"    // 0 = forever
    static let allowAgentScreenshots = "allowAgentScreenshots"  // MCP take_screenshot
    static let hideAgentItems = "hideAgentItems"  // panel filter next to search
    static let secretClipboardMode = "secretClipboardMode"  // SecretClipboardMode raw value
    static let collectStats = "collectStats"  // usage statistics
    static let statsKeepDays = "statsKeepDays"  // 0 = forever

    static var maxItems: Int {
        let n = UserDefaults.standard.integer(forKey: historyMaxItems)
        return n > 0 ? n : .max
    }
    static var maxAge: TimeInterval {
        let days = UserDefaults.standard.integer(forKey: historyMaxDays)
        return days > 0 ? TimeInterval(days) * 24 * 3600 : .infinity
    }

    static var ignoredBundleIDs: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: ignoredApps) ?? [])
    }

    static func register() {
        UserDefaults.standard.register(defaults: [
            soundOnCopy: false, copySound: "Tink",
            soundOnPaste: false, pasteSound: "Pop",
            confirmSecretReveal: false,
            historyMaxItems: 1000, historyMaxDays: 30,
            allowAgentScreenshots: false,
            secretClipboardMode: SecretClipboardMode.afterOnePaste.rawValue,
            collectStats: true, statsKeepDays: 365,
        ])
    }

    static func bool(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
    static var secretMode: SecretClipboardMode { SecretClipboardMode(rawValue: string(secretClipboardMode)) ?? .afterOnePaste }
    static func string(_ key: String) -> String { UserDefaults.standard.string(forKey: key) ?? "" }

    /// System alert sounds available in /System/Library/Sounds.
    static var systemSounds: [String] {
        let dir = URL(fileURLWithPath: "/System/Library/Sounds")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    @MainActor static func play(_ name: String) {
        NSSound(named: NSSound.Name(name))?.play()
    }

    @MainActor static func playIfEnabled(toggle: String, sound: String) {
        if bool(toggle) { play(string(sound)) }
    }
}

/// Command-line tool installation (symlink in ~/.local/bin, no sudo).
enum CLIInstaller {
    static var bundledTool: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/pasternak-cli") }
    /// Replaced by a made-up home only when drawing README images.
    nonisolated(unsafe) static var home = FileManager.default.homeDirectoryForCurrentUser
    static var link: URL { home.appendingPathComponent(".local/bin/pasternak") }

    static var isInstalled: Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == bundledTool.path
    }

    static func install() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? fm.destinationOfSymbolicLink(atPath: link.path)) != nil || fm.fileExists(atPath: link.path) {
            try fm.removeItem(at: link)
        }
        try fm.createSymbolicLink(at: link, withDestinationURL: bundledTool)
    }

    static var claudeCommand: String { "claude mcp add pasternak -- \(link.path) mcp" }
    static var codexCommand: String { "codex mcp add pasternak -- \(link.path) mcp" }
    static var jsonConfig: String {
        """
        "pasternak": { "command": "\(link.path)", "args": ["mcp"] }
        """
    }
}
