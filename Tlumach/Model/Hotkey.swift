import AppKit
import Carbon.HIToolbox

/// A key combination: a virtual key code plus ⌘ ⌥ ⌃ ⇧.
struct Hotkey: Equatable, Sendable {
    var keyCode: UInt16
    var modifiers: NSEvent.ModifierFlags

    static let defaultOpen = Hotkey(keyCode: UInt16(kVK_ANSI_K), modifiers: [.option, .command])

    /// Only the modifiers a shortcut can carry.
    static let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(Self.relevantModifiers)
    }

    init(event: NSEvent) {
        self.init(keyCode: event.keyCode, modifiers: event.modifierFlags)
    }

    /// A global shortcut needs ⌘, ⌥ or ⌃; ⇧ alone would eat ordinary typing.
    var isValidGlobal: Bool {
        !modifiers.isDisjoint(with: [.command, .option, .control])
    }

    /// "⌥⌘K", in Apple's modifier order.
    var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + KeyName.name(for: keyCode)
    }

    /// The key as an NSMenuItem key equivalent ("k"), when it has one.
    var menuKeyEquivalent: String? {
        let name = KeyName.name(for: keyCode)
        return name.count == 1 && name.unicodeScalars.allSatisfy(\.isASCII) ? name.lowercased() : nil
    }
}

/// Printable names for virtual key codes.
enum KeyName {
    private static let special: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫",
        kVK_Escape: "⎋", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_DownArrow: "↓", kVK_UpArrow: "↑",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_ANSI_KeypadEnter: "⌤",
    ]

    /// The key's name on the user's Latin (ASCII-capable) layout, so a
    /// shortcut reads "⌥⌘K" even while typing Cyrillic.
    static func name(for keyCode: UInt16) -> String {
        if let name = special[Int(keyCode)] { return name }
        if let typed = asciiCharacter(for: keyCode), !typed.isEmpty {
            return typed.uppercased()
        }
        return "#\(keyCode)"
    }

    private static func asciiCharacter(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars
            )
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}
