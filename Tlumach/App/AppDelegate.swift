import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var openHotkey: GlobalHotkey?
    private let selectionReader = SelectionReader()
    private let doubleCopy = DoubleCopyMonitor()
    private var accessWatcher: Task<Void, Never>?
    private var settingsWindow: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panelController = PanelController()
        self.panelController = panelController
        let state = panelController.state

        statusItemController = StatusItemController(actions: .init(
            open: { panelController.show() },
            isDoubleCopyOn: { state.settings.doubleCopy },
            toggleDoubleCopy: { [weak self] in
                state.setDoubleCopy(!state.settings.doubleCopy)
                self?.updateDoubleCopy()
            },
            requestAccess: { AccessibilityAccess.request() },
            openHotkey: { state.settings.hotkey },
            openSettings: { [weak self] in self?.showSettings() }
        ))

        registerOpenHotkey()

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        doubleCopy.onDoubleCopy = { text in panelController.show(text: text) }
        updateDoubleCopy()
        accessWatcher = AccessibilityAccess.observe { [weak self] _ in
            self?.updateDoubleCopy()
            self?.panelController?.updateAccessHint()
            self?.settingsWindow?.refresh()
        }
    }

    // MARK: - Open-panel shortcut

    /// Registers the saved shortcut. Returns false when the system refuses
    /// it (another app owns the same combination).
    @discardableResult
    private func registerOpenHotkey() -> Bool {
        guard let hotkey = panelController?.state.settings.hotkey else { return false }
        openHotkey = nil
        openHotkey = makeHotkey(hotkey)
        if openHotkey == nil {
            Log.input.error("open shortcut \(hotkey.displayString, privacy: .public) is taken")
        }
        return openHotkey != nil
    }

    private func makeHotkey(_ hotkey: Hotkey) -> GlobalHotkey? {
        GlobalHotkey(keyCode: Int(hotkey.keyCode), modifiers: hotkey.modifiers) { [weak self] in
            self?.hotkeyPressed()
        }
    }

    /// Switches to a new shortcut, keeping the old one when the new one
    /// can't be registered.
    private func setOpenHotkey(_ hotkey: Hotkey) -> String? {
        guard let state = panelController?.state else { return nil }
        openHotkey = nil // free the old combination first, in case it is the same
        guard let registered = makeHotkey(hotkey) else {
            registerOpenHotkey()
            return String(localized: "Another app already uses this shortcut.", comment: "Shortcut recorder error")
        }
        openHotkey = registered
        state.setHotkey(hotkey)
        return nil
    }

    private func showSettings() {
        guard let state = panelController?.state else { return }
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(state: state, actions: .init(
                setHotkey: { [weak self] hotkey in self?.setOpenHotkey(hotkey) },
                pauseHotkey: { [weak self] paused in
                    if paused {
                        self?.openHotkey = nil
                    } else if self?.openHotkey == nil {
                        self?.registerOpenHotkey()
                    }
                },
                setDoubleCopy: { [weak self] enabled in
                    state.setDoubleCopy(enabled)
                    self?.updateDoubleCopy()
                }
            ))
        }
        panelController?.hide()
        settingsWindow?.show()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// ⌥⌘K: closes the panel, or opens it on the text selected in the
    /// frontmost app. The selection is read before the panel takes focus.
    private func hotkeyPressed() {
        guard let panelController else { return }
        if panelController.isVisible {
            panelController.toggle()
            return
        }
        let reader = selectionReader
        Task {
            let text = await reader.selectedText()
            panelController.show(text: text)
        }
    }

    /// Services → "Translate with Tlumach": the system hands over the
    /// selected text, so this works without the Accessibility permission.
    @objc(translateService:userData:error:)
    func translateService(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        Log.input.debug("service invoked, types: \(pasteboard.types?.map(\.rawValue) ?? [], privacy: .public)")
        guard let text = pasteboard.string(forType: .string), !text.allSatisfy(\.isWhitespace) else {
            error.pointee = String(localized: "No text to translate.", comment: "Services error") as NSString
            return
        }
        panelController?.show(text: text)
    }

    /// The ⌘C+C monitor runs while it is switched on and permitted.
    private func updateDoubleCopy() {
        let wanted = panelController?.state.settings.doubleCopy ?? false
        if wanted && AccessibilityAccess.isGranted {
            doubleCopy.start()
        } else {
            doubleCopy.stop()
        }
    }
}
