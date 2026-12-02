import AppKit
import ApplicationServices

/// What the focused element of the frontmost app says about its selection.
enum FocusedSelection: Equatable, Sendable {
    case text(String)
    /// The element answers but nothing is selected.
    case none
    /// No answer: no permission, no focused element, or an app that doesn't
    /// expose its selection (many Electron and web views).
    case unavailable
}

/// Reads the selection through the Accessibility API.
struct AXSelectionSource: Sendable {
    /// How long to wait for a busy app before giving up on it.
    var timeout: Float = 0.25

    @MainActor
    func read() -> FocusedSelection {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, timeout)

        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return .unavailable }
        let element = focused as! AXUIElement // swiftlint:disable:this force_cast
        AXUIElementSetMessagingTimeout(element, timeout)

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value) == .success
        else { return .unavailable }
        guard let text = value as? String else { return .unavailable }
        return text.isEmpty ? .none : .text(text)
    }
}

/// Gets the text selected in the frontmost app: through Accessibility when
/// the app exposes it, otherwise by sending ⌘C and reading the clipboard,
/// which is then put back the way it was.
///
/// Must run before the panel takes keyboard focus, or the ⌘C lands in it.
@MainActor
struct SelectionReader {
    var isTrusted: @MainActor () -> Bool = { AccessibilityAccess.isGranted }
    var focusedSelection: @MainActor () -> FocusedSelection = { AXSelectionSource().read() }
    var sendCopy: @MainActor () -> Void = { CopyKeystroke.post() }
    /// Whether the frontmost app's Copy menu item is enabled; nil when its
    /// menu can't be read.
    var isCopyEnabled: @MainActor () -> Bool? = { CopyMenuItem.isEnabledInFrontmostApp() }
    var pasteboard: NSPasteboard = .general
    /// How long the copied text may take to reach the clipboard.
    var copyTimeout: Duration = .milliseconds(300)

    func selectedText() async -> String? {
        guard isTrusted() else { return nil }
        switch focusedSelection() {
        case .text(let text):
            return text
        case .none:
            // Don't fall back to ⌘C here: some apps (VS Code, Xcode) copy
            // the whole current line when nothing is selected.
            return nil
        case .unavailable:
            // A disabled Copy item means nothing is selected; sending ⌘C
            // anyway only makes the app beep.
            if isCopyEnabled() == false {
                Log.input.debug("copy fallback skipped: Copy is disabled")
                return nil
            }
            return await copyViaClipboard()
        }
    }

    private func copyViaClipboard() async -> String? {
        let saved = PasteboardSnapshot(pasteboard)
        let before = pasteboard.changeCount
        sendCopy()

        guard await waitForChange(from: before) else { return nil }
        let text = pasteboard.string(forType: .string)
        saved.restore(to: pasteboard)
        return text.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Polls the clipboard until its change count moves or time runs out.
    private func waitForChange(from count: Int) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + copyTimeout
        while clock.now < deadline {
            if pasteboard.changeCount != count { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return pasteboard.changeCount != count
    }
}

/// The Copy item of the frontmost app's menu bar, found through
/// Accessibility as the item whose shortcut is a bare ⌘C.
enum CopyMenuItem {
    @MainActor
    static func isEnabledInFrontmostApp() -> Bool? {
        NSWorkspace.shared.frontmostApplication.flatMap(isEnabled(in:))
    }

    @MainActor
    static func isEnabled(in app: NSRunningApplication) -> Bool? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard let menuBar: AXUIElement = attribute(element, kAXMenuBarAttribute) else { return nil }
        // Menu bar → top-level menus (File, Edit, …) → their menu → items.
        for top in children(of: menuBar) {
            for menu in children(of: top) {
                for item in children(of: menu) where isCopyShortcut(item) {
                    let enabled: Bool? = attribute(item, kAXEnabledAttribute)
                    return enabled
                }
            }
        }
        return nil
    }

    private static func isCopyShortcut(_ item: AXUIElement) -> Bool {
        guard let char: String = attribute(item, kAXMenuItemCmdCharAttribute),
              char.uppercased() == "C"
        else { return false }
        // 0 is ⌘ alone (kAXMenuItemModifierNone).
        let modifiers: Int? = attribute(item, kAXMenuItemCmdModifiersAttribute)
        return modifiers == 0
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) ?? []
    }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}

/// Posts a bare ⌘C to whatever app has keyboard focus.
enum CopyKeystroke {
    static func post() {
        // A private source keeps the modifiers still held from the hotkey
        // (⌥ of ⌥⌘K) out of the event: ⌥⌘C is "Copy Style" in many apps.
        let source = CGEventSource(stateID: .privateState)
        let c: CGKeyCode = 8 // kVK_ANSI_C
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: c, keyDown: keyDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}

/// Every item on a pasteboard, with all its types, so it can be put back.
struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    init(_ pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            var types: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { types[type] = data }
            }
            return types
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        }
        pasteboard.writeObjects(restored)
    }
}
