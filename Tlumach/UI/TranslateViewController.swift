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

        view = background
    }

    /// What the last action did ("translating…", an error); nil shows hints.
    var statusMessage: String? {
        didSet { updateStatus() }
    }
    private var hints = ""

    /// Shows the pair, engine and switches held by `state`.
    func render(_ state: PanelState) {
        sourceChip.title = state.sourceChip
        sourceChip.toolTip = state.source.name
        targetChip.title = state.targetChip
        targetChip.toolTip = state.target.name
        engineChip.title = state.settings.engine.title
        let auto = state.settings.autoTranslate ? "translate while typing" : "⌘↩ to translate"
        hints = "\(auto) · Esc close · F1 shortcuts"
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
        view.window?.makeFirstResponder(sourceTextView)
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
