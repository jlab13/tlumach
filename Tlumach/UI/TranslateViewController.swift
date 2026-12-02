import AppKit

/// Layout of the overlay: a header with language and engine chips, the
/// source and translation panes side by side, and a status line.
/// The controller only draws; `PanelController` owns the behaviour.
@MainActor
final class TranslateViewController: NSViewController {
    let sourceChip = TranslateViewController.makeChip(title: "Auto")
    let swapButton = TranslateViewController.makeSwapButton()
    let targetChip = TranslateViewController.makeChip(title: "UK")
    let engineChip = TranslateViewController.makeChip(title: "Google")

    private(set) var sourceTextView: NSTextView!
    private(set) var targetTextView: NSTextView!
    let statusLabel = NSTextField(labelWithString: "")
    let picker = LanguagePickerView()
    let help = ShortcutsHelpView()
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

        let header = NSStackView(views: [sourceChip, swapButton, targetChip, NSView(), engineChip])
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

        let column = NSStackView(views: [header, panes, statusLabel])
        column.orientation = .vertical
        column.alignment = .leading
        // The default, .gravityAreas, leaves the panes at zero height.
        column.distribution = .fill
        column.spacing = 10
        column.translatesAutoresizingMaskIntoConstraints = false
        for view in [header, panes] {
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        // Panes take all spare height; header and status keep their own.
        panes.setHuggingPriority(.defaultLow, for: .vertical)
        statusLabel.setContentHuggingPriority(.required, for: .vertical)
        sourceScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true

        background.addSubview(column)
        NSLayoutConstraint.activate([
            // Leave room for the transparent title bar at the top.
            column.topAnchor.constraint(equalTo: background.topAnchor, constant: 30),
            column.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 16),
            column.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -16),
            column.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -12),
        ])

        coveredViews = [header, panes]
        // Overlays cover everything but the status line.
        for overlay in [picker, help] as [NSView] {
            overlay.isHidden = true
            overlay.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(overlay)
            NSLayoutConstraint.activate([
                overlay.topAnchor.constraint(equalTo: background.topAnchor, constant: 26),
                overlay.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 10),
                overlay.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -10),
                overlay.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -6),
            ])
        }

        view = background
    }

    var isPickerShown: Bool { !picker.isHidden }
    var isHelpShown: Bool { !help.isHidden }

    func showPicker(side: PickerSide, state: PanelState) {
        rememberFocusedPane()
        help.isHidden = true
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
        let covered = isPickerShown || isHelpShown
        for view in coveredViews { view.alphaValue = covered ? 0 : 1 }
    }

    private func rememberFocusedPane() {
        guard !isPickerShown, !isHelpShown else { return }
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
        engineChip.title = state.settings.engine.title
        let auto = state.settings.autoTranslate
            ? String(localized: "translate while typing", comment: "Status line hint")
            : String(localized: "⌘↩ to translate", comment: "Status line hint")
        hints = String(localized: "\(auto) · Esc close · F1 shortcuts", comment: "Status line hints")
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

    // MARK: - Factories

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
