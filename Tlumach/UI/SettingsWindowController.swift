import AppKit

/// The Settings window: the open-panel shortcut, ⌘C+C, launch at login and
/// the Accessibility permission.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    struct Actions {
        /// Tries a new open-panel shortcut; returns an error message when
        /// it can't be registered.
        var setHotkey: (Hotkey) -> String?
        /// The live shortcut steps aside while a new one is recorded.
        var pauseHotkey: (Bool) -> Void
        var setDoubleCopy: (Bool) -> Void
    }

    private let state: PanelState
    private let actions: Actions

    private let recorder: ShortcutRecorder
    private let hotkeyMessage = NSTextField(labelWithString: "")
    private let doubleCopyBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let loginBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let loginMessage = NSTextField(wrappingLabelWithString: "")
    private let loginApproveButton = NSButton()
    private let accessLabel = NSTextField(labelWithString: "")
    private let accessButton = NSButton()

    init(state: PanelState, actions: Actions) {
        self.state = state
        self.actions = actions
        recorder = ShortcutRecorder(hotkey: state.settings.hotkey)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 260),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = String(localized: "Tlumach Settings", comment: "Settings window title")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.contentView = makeContent()
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
        refresh()
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Re-reads everything that can change behind the window's back.
    func refresh() {
        recorder.hotkey = state.settings.hotkey
        doubleCopyBox.state = state.settings.doubleCopy ? .on : .off

        let granted = AccessibilityAccess.isGranted
        doubleCopyBox.isEnabled = granted
        accessLabel.stringValue = granted
            ? String(localized: "Allowed: the panel shortcut and ⌘C+C can read the selection.", comment: "Settings: Accessibility granted")
            : String(localized: "Not allowed: Tlumach can't read selected text.", comment: "Settings: Accessibility missing")
        accessButton.isHidden = granted

        let login = LoginItem.state
        loginBox.state = login == .off ? .off : .on
        loginMessage.isHidden = login != .needsApproval
        loginApproveButton.isHidden = login != .needsApproval
        fitToContent()
    }

    /// The window is as tall as what it shows: hidden hints take no room.
    private func fitToContent() {
        guard let window, let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.setContentSize(content.fittingSize)
        window.setFrameTopLeftPoint(topLeft)
    }

    // MARK: - Layout

    private func makeContent() -> NSView {
        recorder.onRecord = { [weak self] hotkey in self?.actions.setHotkey(hotkey) }
        recorder.onRecordingChange = { [weak self] recording in self?.actions.pauseHotkey(recording) }
        recorder.onMessage = { [weak self] message in
            self?.hotkeyMessage.stringValue = message ?? ""
            self?.hotkeyMessage.isHidden = message == nil
            self?.fitToContent()
        }
        hotkeyMessage.textColor = .systemRed
        hotkeyMessage.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hotkeyMessage.isHidden = true

        let reset = NSButton(
            title: String(localized: "Reset", comment: "Settings: restore the default shortcut"),
            target: self, action: #selector(resetHotkey)
        )
        reset.bezelStyle = .push

        doubleCopyBox.title = String(localized: "Translate on ⌘C+C", comment: "Menu item: toggle the double-copy gesture")
        doubleCopyBox.target = self
        doubleCopyBox.action = #selector(toggleDoubleCopy)

        loginBox.title = String(localized: "Open Tlumach at login", comment: "Settings: launch at login checkbox")
        loginBox.target = self
        loginBox.action = #selector(toggleLogin)
        loginMessage.stringValue = String(
            localized: "macOS asks you to allow it in System Settings → General → Login Items & Extensions.",
            comment: "Settings: login item needs approval"
        )
        loginMessage.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        loginMessage.textColor = .secondaryLabelColor
        loginMessage.preferredMaxLayoutWidth = 340
        loginApproveButton.title = String(localized: "Open Login Items…", comment: "Settings button")
        loginApproveButton.bezelStyle = .push
        loginApproveButton.controlSize = .small
        loginApproveButton.target = self
        loginApproveButton.action = #selector(openLoginItems)

        accessLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        accessButton.title = String(localized: "Allow reading selected text…", comment: "Button: grant the Accessibility permission")
        accessButton.bezelStyle = .push
        accessButton.controlSize = .small
        accessButton.target = self
        accessButton.action = #selector(requestAccess)

        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        func column(_ views: [NSView]) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 6
            return stack
        }
        let shortcutRow = NSStackView(views: [recorder, reset])
        shortcutRow.spacing = 8

        let grid = NSGridView(views: [
            [label(String(localized: "Open the panel:", comment: "Settings label")), column([shortcutRow, hotkeyMessage])],
            [label(String(localized: "Selected text:", comment: "Settings label")), column([accessLabel, accessButton, doubleCopyBox])],
            [label(String(localized: "Startup:", comment: "Settings label")), column([loginBox, loginMessage, loginApproveButton])],
        ])
        grid.rowSpacing = 18
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -24),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
        ])
        return content
    }

    // MARK: - Actions

    @objc private func resetHotkey() {
        recorder.stop()
        if let error = actions.setHotkey(.defaultOpen) {
            hotkeyMessage.stringValue = error
            hotkeyMessage.isHidden = false
        } else {
            recorder.hotkey = .defaultOpen
            hotkeyMessage.isHidden = true
        }
    }

    @objc private func toggleDoubleCopy() {
        actions.setDoubleCopy(doubleCopyBox.state == .on)
    }

    @objc private func toggleLogin() {
        if let error = LoginItem.set(loginBox.state == .on) {
            let alert = NSAlert()
            alert.messageText = String(localized: "Couldn't change the login item", comment: "Alert title")
            alert.informativeText = error
            alert.beginSheetModal(for: window!)
        }
        refresh()
    }

    @objc private func openLoginItems() {
        LoginItem.openSettings()
    }

    @objc private func requestAccess() {
        AccessibilityAccess.request()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refresh()
    }

    func windowWillClose(_ notification: Notification) {
        recorder.stop()
    }
}
