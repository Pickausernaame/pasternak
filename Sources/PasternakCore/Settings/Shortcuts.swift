import Foundation

/// A global keyboard shortcut: a virtual key code plus modifiers, with the key's label for display.
public struct Shortcut: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    public var keyCode: UInt16
    public var modifiers: Modifiers
    /// What the key shows on the keyboard, e.g. "V" or "4".
    public var key: String

    public init(keyCode: UInt16, modifiers: Modifiers, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key.uppercased()
    }

    /// `⌃⌥⇧⌘V`, in the order macOS menus use.
    public var display: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s + key
    }

    /// A global shortcut needs ⌘, ⌥ or ⌃: a bare key or ⇧+key would fire while typing.
    public var isValid: Bool { !modifiers.intersection([.command, .option, .control]).isEmpty }

    public static func == (a: Shortcut, b: Shortcut) -> Bool {
        a.keyCode == b.keyCode && a.modifiers == b.modifiers
    }
}

/// Everything Pasternak can bind to a global shortcut.
public enum ShortcutAction: String, CaseIterable, Sendable {
    case openPanel, captureWindow, captureScreen, captureArea, recordScreen, captureScrolling

    public var title: String {
        switch self {
        case .openPanel: "Open Pasternak"
        case .captureWindow: "Capture Window"
        case .captureScreen: "Capture Screen"
        case .captureArea: "Capture Area"
        case .recordScreen: "Record Screen"
        case .captureScrolling: "Capture Scrolling Window"
        }
    }

    /// ⌘⇧V for the panel; screenshots use ⌥⇧ with the digits macOS uses (3 screen, 4 area, 5 recording).
    public var defaultShortcut: Shortcut {
        switch self {
        case .openPanel: Shortcut(keyCode: 9, modifiers: [.command, .shift], key: "V")
        case .captureWindow: Shortcut(keyCode: 19, modifiers: [.option, .shift], key: "2")
        case .captureScreen: Shortcut(keyCode: 20, modifiers: [.option, .shift], key: "3")
        case .captureArea: Shortcut(keyCode: 21, modifiers: [.option, .shift], key: "4")
        case .recordScreen: Shortcut(keyCode: 23, modifiers: [.option, .shift], key: "5")
        case .captureScrolling: Shortcut(keyCode: 22, modifiers: [.option, .shift], key: "6")
        }
    }
}

/// The user's shortcuts in UserDefaults. An action with nothing stored uses its default; one turned off stores "off".
public struct ShortcutStore: Sendable {
    public enum SetResult: Equatable, Sendable { case saved, invalid, conflict(ShortcutAction) }

    private let defaultsName: String?
    private var defaults: UserDefaults { defaultsName.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    /// `suiteName` is for tests; the app uses the standard defaults.
    public init(suiteName: String? = nil) { defaultsName = suiteName }

    private static func key(_ action: ShortcutAction) -> String { "shortcut." + action.rawValue }
    private static let off = "off"

    public func shortcut(for action: ShortcutAction) -> Shortcut? {
        switch defaults.object(forKey: Self.key(action)) {
        case nil: action.defaultShortcut
        case let s as String where s == Self.off: nil
        case let data as Data: (try? JSONDecoder().decode(Shortcut.self, from: data)) ?? action.defaultShortcut
        default: action.defaultShortcut
        }
    }

    /// Saves `shortcut` (nil turns the action off) unless it is invalid or another action already uses it.
    @discardableResult
    public func set(_ shortcut: Shortcut?, for action: ShortcutAction) -> SetResult {
        guard let shortcut else {
            defaults.set(Self.off, forKey: Self.key(action))
            return .saved
        }
        guard shortcut.isValid else { return .invalid }
        if let other = ShortcutAction.allCases.first(where: { $0 != action && self.shortcut(for: $0) == shortcut }) {
            return .conflict(other)
        }
        if shortcut == action.defaultShortcut {
            defaults.removeObject(forKey: Self.key(action))
        } else {
            defaults.set(try? JSONEncoder().encode(shortcut), forKey: Self.key(action))
        }
        return .saved
    }

    public func resetAll() {
        for action in ShortcutAction.allCases { defaults.removeObject(forKey: Self.key(action)) }
    }
}
