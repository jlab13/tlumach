import AppKit

/// What a key press inside the panel asks for. Resolved from the event
/// alone, so the key map can be tested without a window.
enum PanelCommand: Equatable {
    case escape
    case translateNow
    case swap
    case pickSource
    case pickTarget
    case focusSource
    case focusTarget
    case nextPane
    case copyTranslation
    case translateClipboard
    case clear
    case toggleAutoTranslate
    case switchEngine
    case deepLKey
    case help
    /// A standard edit action (cut, copy, paste, select all, undo, redo)
    /// for the focused text: an agent app has no Edit menu to send it.
    case edit(Selector)

    private enum KeyCode {
        static let escape: UInt16 = 53
        static let returnKey: UInt16 = 36
        static let keypadEnter: UInt16 = 76
        static let tab: UInt16 = 48
        static let f1: UInt16 = 122
        static let one: UInt16 = 18
        static let two: UInt16 = 19
        static let slash: UInt16 = 44
    }

    init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let command = modifiers == [.command]
        let commandShift = modifiers == [.command, .shift]

        switch event.keyCode {
        case KeyCode.escape where modifiers.isEmpty:
            self = .escape; return
        case KeyCode.returnKey where command, KeyCode.keypadEnter where command:
            self = .translateNow; return
        case KeyCode.tab where modifiers.isEmpty || modifiers == [.shift]:
            self = .nextPane; return
        case KeyCode.f1 where modifiers.isEmpty:
            self = .help; return
        case KeyCode.one where command:
            self = .focusSource; return
        case KeyCode.two where command:
            self = .focusTarget; return
        case KeyCode.slash where command:
            self = .help; return
        default:
            break
        }

        guard command || commandShift, let key = Self.latinKey(for: event) else { return nil }
        switch (key, command) {
        case ("s", true): self = .swap
        case ("l", true): self = .pickSource
        case ("l", false): self = .pickTarget
        case ("p", true): self = .toggleAutoTranslate
        case ("e", true): self = .switchEngine
        case ("e", false): self = .deepLKey
        case ("c", false): self = .copyTranslation
        case ("v", false): self = .translateClipboard
        case ("x", false): self = .clear
        case ("x", true): self = .edit(#selector(NSText.cut(_:)))
        case ("c", true): self = .edit(#selector(NSText.copy(_:)))
        case ("v", true): self = .edit(#selector(NSText.paste(_:)))
        case ("a", true): self = .edit(#selector(NSText.selectAll(_:)))
        case ("z", true): self = .edit(Selector(("undo:")))
        case ("z", false): self = .edit(Selector(("redo:")))
        default: return nil
        }
    }

    /// The letter a ⌘-shortcut means. Layouts like Ukrainian type Latin
    /// letters while ⌘ is held; when one doesn't, the US key position decides.
    static func latinKey(for event: NSEvent) -> String? {
        if let typed = event.characters?.lowercased(), typed.count == 1,
           let scalar = typed.unicodeScalars.first, scalar.isASCII, scalar.properties.isAlphabetic {
            return typed
        }
        return usLetters[event.keyCode]
    }

    /// US-layout letters by virtual key code (kVK_ANSI_*).
    private static let usLetters: [UInt16: String] = [
        0: "a", 1: "s", 6: "z", 7: "x", 8: "c", 9: "v", 14: "e", 35: "p", 37: "l",
    ]
}
