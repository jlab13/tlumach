import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut registered through Carbon's
/// `RegisterEventHotKey`. Needs no permissions and works in every app,
/// including over full-screen spaces.
@MainActor
final class GlobalHotkey {
    private static let signature: OSType = 0x544C_4D43 // 'TLMC'
    private static var actions: [UInt32: () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false

    private var hotKeyRef: EventHotKeyRef?
    private let id: UInt32

    /// Registers `keyCode` (a `kVK_*` virtual key code) with `modifiers`.
    /// Returns nil when the system refuses it, e.g. when another app
    /// already owns the same combination.
    init?(keyCode: Int, modifiers: NSEvent.ModifierFlags, action: @escaping () -> Void) {
        guard Self.installHandlerIfNeeded() else { return nil }

        id = Self.nextID
        Self.nextID += 1

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode),
            Self.carbonModifiers(from: modifiers),
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else { return nil }

        hotKeyRef = ref
        Self.actions[id] = action
    }

    isolated deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        Self.actions[id] = nil
    }

    /// Converts AppKit modifier flags to the Carbon mask `RegisterEventHotKey` expects.
    nonisolated static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        return mask
    }

    private static func installHandlerIfNeeded() -> Bool {
        if handlerInstalled { return true }

        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, hotKeyID.signature == GlobalHotkey.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                // Carbon delivers application events on the main run loop.
                MainActor.assumeIsolated {
                    GlobalHotkey.actions[hotKeyID.id]?()
                }
                return noErr
            },
            1,
            &spec,
            nil,
            nil
        )
        handlerInstalled = status == noErr
        return handlerInstalled
    }
}
