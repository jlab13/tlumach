import AppKit

/// Layout of the overlay: a header with language and engine chips, the
/// source and translation panes side by side, and a status line.
/// The controller only draws; `PanelController` owns the behaviour.
@MainActor
final class TranslateViewController: NSViewController {
    let sourceChip = TranslateViewController.makeChip(title: "Auto")
    let swapButton = TranslateViewController.makeSwapButton()
    let targetChip = TranslateViewController.makeChip(title: "UK")
    /// The engine choice: a standard pop-up menu with the engines, and the
    /// DeepL key item below them.
    let enginePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    /// The menu item that opens the DeepL key panel.
    static let deepLKeyItemTag = -1

    private(set) var sourceTextView: NSTextView!
    private(set) var targetTextView: NSTextView!
    let statusLabel = NSTextField(labelWithString: "")
    /// Shown while Tlumach may not read other apps' selection.
    let accessButton = NSButton(
        title: String(localized: "Allow reading selected text…", comment: "Button: grant the Accessibility permission"),
        target: nil, action: nil
    )
    /// The round "?" next to `accessButton`: explains why access is needed.
    let accessHelpButton = NSButton(title: "", target: nil, action: nil)
    private let accessHelpPopover = NSPopover()

    var isAccessHelpShown: Bool { accessHelpPopover.isShown }

    /// Shows or hides the permission button together with its "?".
    var isAccessHintVisible: Bool {
        get { !accessButton.isHidden }
        set {
            accessButton.isHidden = !newValue
            accessHelpButton.isHidden = !newValue
            if !newValue { accessHelpPopover.close() }
        }
    }
    let picker = LanguagePickerView()
    let help = ShortcutsHelpView()
    let keyPanel = DeepLKeyView()
    /// Header and panes, faded out while an overlay covers them.
    private var coveredViews: [NSView] = []

    override func loadView() {
        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active

        let sourceScroll = Self.makeTextPane(editable: true)
        let targetScroll = Self.makeTextPane(editable: false)
        sourceTextView = sourceScroll.documentView as? NSTextView
        targetTextView = targetScroll.documentView as? NSTextView

        configureEnginePopup()
        let header = NSStackView(views: [sourceChip, swapButton, targetChip, NSView(), enginePopup])
        header.orientation = .horizontal
        header.spacing = 6
        header.setHuggingPriority(.defaultHigh, for: .vertical)

        let divider = NSBox()
        divider.boxType = .separator

        let panes = NSStackView(views: [sourceScroll, divider, targetScroll])
        panes.orientation = .horizontal
        panes.distribution = .fill
        panes.spacing = 8
        NSLayoutConstraint.activate([
            sourceScroll.widthAnchor.constraint(equalTo: targetScroll.widthAnchor),
            // A stacked NSBox does not stretch on its own.
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalTo: panes.heightAnchor),
            sourceScroll.heightAnchor.constraint(equalTo: panes.heightAnchor),
            targetScroll.heightAnchor.constraint(equalTo: panes.heightAnchor),
        ])

        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        accessButton.bezelStyle = .push
        accessButton.controlSize = .small
        accessButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        accessButton.refusesFirstResponder = true
        accessButton.isHidden = true
        accessHelpButton.bezelStyle = .helpButton
        accessHelpButton.controlSize = .small
        accessHelpButton.refusesFirstResponder = true
        accessHelpButton.isHidden = true
        accessHelpButton.toolTip = String(localized: "Why is this needed?", comment: "Tooltip of the help button next to the permission button")
        accessHelpButton.target = self
        accessHelpButton.action = #selector(toggleAccessHelp)
        accessHelpPopover.behavior = .transient
        accessHelpPopover.contentViewController = Self.makeAccessHelpContent()
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let statusRow = NSStackView(views: [statusLabel, NSView(), accessButton, accessHelpButton])
        statusRow.orientation = .horizontal
        statusRow.spacing = 8

        let column = NSStackView(views: [header, panes, statusRow])
        column.orientation = .vertical
        column.alignment = .leading
        // The default, .gravityAreas, leaves the panes at zero height.
        column.distribution = .fill
        column.spacing = 10
        column.translatesAutoresizingMaskIntoConstraints = false
        for view in [header, panes, statusRow] {
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        // Panes take all spare height; header and status keep their own.
        panes.setHuggingPriority(.defaultLow, for: .vertical)
        statusRow.setHuggingPriority(.required, for: .vertical)
        sourceScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true

        background.addSubview(column)
        NSLayoutConstraint.activate([
            // Leave room for the transparent title bar at the top.
            column.topAnchor.constraint(equalTo: background.topAnchor, constant: 36),
            column.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 16),
            column.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -16),
            column.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -12),
        ])

        coveredViews = [header, panes]
        // Overlays cover everything but the status line.
        for overlay in [picker, help, keyPanel] as [NSView] {
            overlay.isHidden = true
            overlay.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(overlay)
            NSLayoutConstraint.activate([
                overlay.topAnchor.constraint(equalTo: background.topAnchor, constant: 32),
                overlay.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 10),
                overlay.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -10),
                overlay.bottomAnchor.constraint(equalTo: statusRow.topAnchor, constant: -6),
            ])
        }

        view = background
    }

    var isPickerShown: Bool { !picker.isHidden }
    var isHelpShown: Bool { !help.isHidden }
    var isKeyPanelShown: Bool { !keyPanel.isHidden }

    func showKeyPanel(hasKey: Bool, usage: DeepLUsage?) {
        rememberFocusedPane()
        picker.isHidden = true
        help.isHidden = true
        keyPanel.isHidden = false
        updateCovered()
        keyPanel.present(hasKey: hasKey, usage: usage)
    }

    func hideKeyPanel() {
        guard isKeyPanelShown else { return }
        keyPanel.isHidden = true
        updateCovered()
        restoreFocus()
    }

    func showPicker(side: PickerSide, state: PanelState) {
        rememberFocusedPane()
        help.isHidden = true
        keyPanel.isHidden = true
        picker.isHidden = false
        updateCovered()
        picker.present(side: side, source: state.settings.source, target: state.settings.target)
    }

    /// Hides the picker and returns the caret to the pane it came from.
    func hidePicker() {
        guard isPickerShown else { return }
        picker.isHidden = true
        updateCovered()
        restoreFocus()
    }

    func toggleHelp() {
        if isHelpShown {
            hideHelp()
        } else {
            rememberFocusedPane()
            picker.isHidden = true
            keyPanel.isHidden = true
            help.isHidden = false
            updateCovered()
            // Keep keys away from the panes while the list covers them.
            view.window?.makeFirstResponder(nil)
        }
    }

    func hideHelp() {
        guard isHelpShown else { return }
        help.isHidden = true
        updateCovered()
        restoreFocus()
    }

    /// The pane that had the caret before an overlay took it.
    private var lastFocusedPane: NSTextView?

    /// The overlays are translucent, so what they cover must not show through.
    private func updateCovered() {
        let covered = isPickerShown || isHelpShown || isKeyPanelShown
        for view in coveredViews { view.alphaValue = covered ? 0 : 1 }
    }

    private func rememberFocusedPane() {
        guard !isPickerShown, !isHelpShown, !isKeyPanelShown else { return }
        let responder = view.window?.firstResponder
        lastFocusedPane = responder === targetTextView ? targetTextView : sourceTextView
    }

    private func restoreFocus() {
        view.window?.makeFirstResponder(lastFocusedPane ?? sourceTextView)
    }

    /// What the last action did ("translating…", an error); nil shows hints.
    var statusMessage: String? {
        didSet { updateStatus() }
    }
    private var hints = ""

    /// Shows the pair, engine and switches held by `state`.
    func render(_ state: PanelState) {
        sourceChip.title = state.sourceChip
        sourceChip.toolTip = state.source.displayName
        targetChip.title = state.targetChip
        targetChip.toolTip = state.target.displayName
        let auto = state.settings.autoTranslate
            ? String(localized: "translate while typing", comment: "Status line hint")
            : String(localized: "⌘↩ to translate", comment: "Status line hint")
        hints = String(localized: "\(auto) · Esc close · F1 shortcuts", comment: "Status line hints")
        help.reload(openShortcut: state.settings.hotkey.displayString)
        updateStatus()
    }

    private func updateStatus() {
        statusLabel.stringValue = statusMessage ?? hints
        statusLabel.toolTip = statusMessage
    }

    /// Empties both panes and puts the caret back in the source pane.
    func reset() {
        sourceTextView.string = ""
        targetTextView.string = ""
        sourceTextView.undoManager?.removeAllActions()
        statusMessage = nil
    }

    func focusSource() {
        focus(sourceTextView)
    }

    func focusTarget() {
        focus(targetTextView)
    }

    /// Tab / ⇧Tab: there are only two panes, so both go to the other one.
    func focusOtherPane() {
        let current = view.window?.firstResponder as? NSTextView
        focus(current === sourceTextView ? targetTextView : sourceTextView)
    }

    private func focus(_ pane: NSTextView) {
        view.window?.makeFirstResponder(pane)
    }

    @objc private func toggleAccessHelp() {
        if accessHelpPopover.isShown {
            accessHelpPopover.close()
        } else {
            accessHelpPopover.show(relativeTo: accessHelpButton.bounds, of: accessHelpButton, preferredEdge: .maxY)
        }
    }

    // MARK: - Engine menu

    private func configureEnginePopup() {
        enginePopup.controlSize = .small
        enginePopup.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        enginePopup.refusesFirstResponder = true
        enginePopup.autoenablesItems = false
        let menu = enginePopup.menu!
        for (index, engine) in EngineID.allCases.enumerated() {
            let item = NSMenuItem(title: engine.title, action: nil, keyEquivalent: "")
            item.tag = index
            item.representedObject = engine.rawValue
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let key = NSMenuItem(
            title: String(localized: "DeepL API Key…", comment: "Engine menu item: set, replace or forget the DeepL key"),
            action: nil, keyEquivalent: ""
        )
        key.tag = Self.deepLKeyItemTag
        menu.addItem(key)
    }

    /// The engine the user picked from the menu, or nil for the key item.
    var chosenEngine: EngineID? {
        (enginePopup.selectedItem?.representedObject as? String).flatMap(EngineID.init(rawValue:))
    }

    /// Selects `engine` and names the DeepL item after the key's state:
    /// "DeepL…" when choosing it needs a key first, the month's usage on the
    /// button while DeepL is chosen.
    func updateEngineMenu(selected engine: EngineID, hasDeepLKey: Bool, usage: DeepLUsage?) {
        for item in enginePopup.itemArray {
            guard let id = (item.representedObject as? String).flatMap(EngineID.init(rawValue:)) else { continue }
            if id == .deepl {
                if !hasDeepLKey {
                    item.title = "DeepL…"
                } else if engine == .deepl, let usage {
                    item.title = "DeepL · \(usage.short)"
                } else {
                    item.title = "DeepL"
                }
            }
            if id == engine { enginePopup.select(item) }
        }
    }

    // MARK: - Factories

    private static func makeAccessHelpContent() -> NSViewController {
        let title = NSTextField(labelWithString: String(
            localized: "Why Tlumach asks for Accessibility access",
            comment: "Title of the popover explaining the Accessibility permission"
        ))
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.lineBreakMode = .byWordWrapping
        title.maximumNumberOfLines = 0
        title.preferredMaxLayoutWidth = 300

        let why = String(
            localized: "macOS lets an app read text selected in other apps only with the Accessibility permission (Privacy & Security → Accessibility). Tlumach uses it for two things: the panel shortcut (⌥⌘K unless you changed it) opens the panel already translating what you selected, and ⌘C+C translates what you copy.",
            comment: "Popover explaining the Accessibility permission, first paragraph"
        )
        let privacy = String(
            localized: "The selection is read only when you press these keys, and the text goes only to the translation engine you chose. Without the permission, everything else works: type or paste text into the panel.",
            comment: "Popover explaining the Accessibility permission, second paragraph"
        )
        let body = NSTextField(wrappingLabelWithString: why + "\n\n" + privacy)
        body.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        body.textColor = .secondaryLabelColor
        body.preferredMaxLayoutWidth = 300

        let stack = NSStackView(views: [title, body])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        // The popover sizes itself to the fitting size of its view, which
        // ignores a stack view's edgeInsets; pad with constraints instead.
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            title.widthAnchor.constraint(equalToConstant: 300),
            body.widthAnchor.constraint(equalToConstant: 300),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
        ])

        let controller = NSViewController()
        controller.view = container
        return controller
    }

    private static func makeChip(title: String) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.bezelStyle = .push
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        button.refusesFirstResponder = true
        return button
    }

    private static func makeSwapButton() -> NSButton {
        let image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: "Swap languages")
        let button = NSButton(image: image ?? NSImage(), target: nil, action: nil)
        button.bezelStyle = .push
        button.controlSize = .small
        button.isBordered = false
        button.refusesFirstResponder = true
        return button
    }

    private static func makeTextPane(editable: Bool) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        if let text = scroll.documentView as? NSTextView {
            text.isEditable = editable
            text.isSelectable = true
            text.isRichText = false
            text.allowsUndo = editable
            text.drawsBackground = false
            text.font = .systemFont(ofSize: 15)
            text.textContainerInset = NSSize(width: 2, height: 6)
            text.isAutomaticQuoteSubstitutionEnabled = false
            text.isAutomaticDashSubstitutionEnabled = false
            text.isAutomaticTextReplacementEnabled = false
            text.isAutomaticSpellingCorrectionEnabled = false
            text.isContinuousSpellCheckingEnabled = false
            text.usesFindBar = false
        }
        return scroll
    }
}
