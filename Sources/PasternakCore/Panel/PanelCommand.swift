import Foundation

/// A key press, decoupled from NSEvent. `characters` should be `charactersIgnoringModifiers`.
public struct KeyInput: Sendable {
    public var keyCode: UInt16
    public var characters: String
    public var command, shift, control, option: Bool
    public init(keyCode: UInt16, characters: String, command: Bool, shift: Bool, control: Bool, option: Bool) {
        self.keyCode = keyCode
        self.characters = characters
        self.command = command
        self.shift = shift
        self.control = control
        self.option = option
    }
}

public enum PanelCommand: Equatable, Sendable {
    case moveLeft, moveRight, extendLeft, extendRight, paste(plain: Bool), pasteIndex(Int), deleteSelected, toggleSecret, togglePin, edit, escape, typeText(String), backspace
}

public enum PanelKeymap {
    enum Code {
        static let left: UInt16 = 123, right: UInt16 = 124, returnKey: UInt16 = 36, keypadEnter: UInt16 = 76
        static let escape: UInt16 = 53, delete: UInt16 = 51
    }

    public static func command(for k: KeyInput) -> PanelCommand? {
        switch k.keyCode {
        case Code.left: return k.shift ? .extendLeft : .moveLeft
        case Code.right: return k.shift ? .extendRight : .moveRight
        case Code.returnKey, Code.keypadEnter: return .paste(plain: k.shift)
        case Code.escape: return .escape
        case Code.delete: return k.command ? .deleteSelected : .backspace
        default: break
        }
        if k.command {
            if let digit = Int(k.characters), (1...9).contains(digit) { return .pasteIndex(digit - 1) }
            if k.keyCode == 1 || k.characters.lowercased() == "s" { return .toggleSecret }  // ⌘S (any layout)
            if k.keyCode == 35 || k.characters.lowercased() == "p" { return .togglePin }    // ⌘P
            if k.keyCode == 14 || k.characters.lowercased() == "e" { return .edit }         // ⌘E
            return nil
        }
        guard !k.control, !k.characters.isEmpty,
              k.characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
              !k.characters.unicodeScalars.contains(where: { (0xF700...0xF8FF).contains($0.value) })
        else { return nil }
        return .typeText(k.characters)
    }
}
