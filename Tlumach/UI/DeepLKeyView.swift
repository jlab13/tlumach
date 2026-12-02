import AppKit

/// Asks for a DeepL API key, laid over the panes: paste, ↩ to check and
/// save, Esc to cancel; "Forget" removes a saved key.
@MainActor
final class DeepLKeyView: NSVisualEffectView {
    static let keysPage = URL(string: "https://www.deepl.com/your-account/keys")!

    var onSubmit: ((String) -> Void)?
    var onForget: (() -> Void)?
    var onCancel: (() -> Void)?

    let keyField = NSSecureTextField()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let forgetButton = NSButton()
    private let saveButton = NSButton()
    private let spinner = NSProgressIndicator()

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 10

        let title = NSTextField(labelWithString: String(localized: "DeepL API key", comment: "Key panel title"))
        title.font = .systemFont(ofSize: 15, weight: .semibold)

        let explanation = NSTextField(wrappingLabelWithString: String(
            localized: "With a key, DeepL translates first and Google backs it up. The Free plan covers 500,000 characters a month. The key is checked with DeepL, which spends no quota, and kept in your keychain.",
            comment: "Key panel explanation"
        ))
        explanation.font = .systemFont(ofSize: 12)
        explanation.textColor = .secondaryLabelColor

        let getKey = NSButton(
            title: String(localized: "Get a key at deepl.com…", comment: "Key panel link button"),
            target: self, action: #selector(openKeysPage)
        )
        getKey.bezelStyle = .push
        getKey.controlSize = .small
        getKey.refusesFirstResponder = true

        keyField.placeholderString = String(localized: "Paste your DeepL API key", comment: "Key field placeholder")
        keyField.target = self
        keyField.action = #selector(submit)

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.isHidden = true

        forgetButton.title = String(localized: "Forget Key", comment: "Key panel button: remove the saved key")
        forgetButton.bezelStyle = .push
        forgetButton.target = self
        forgetButton.action = #selector(forget)
        forgetButton.refusesFirstResponder = true

        let cancel = NSButton(title: String(localized: "Cancel", comment: "Button"), target: self, action: #selector(cancel))
        cancel.bezelStyle = .push
        cancel.refusesFirstResponder = true

        saveButton.title = String(localized: "Check and Save", comment: "Key panel button")
        saveButton.bezelStyle = .push
        saveButton.target = self
        saveButton.action = #selector(submit)
        saveButton.refusesFirstResponder = true

        let statusRow = NSStackView(views: [spinner, statusLabel])
        statusRow.orientation = .horizontal
        statusRow.spacing = 6
        statusRow.alignment = .firstBaseline

        let buttons = NSStackView(views: [forgetButton, NSView(), cancel, saveButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [title, explanation, getKey, keyField, statusRow, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(14, after: getKey)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -14),
            explanation.widthAnchor.constraint(equalTo: stack.widthAnchor),
            keyField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            statusRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Opens with an empty field; `usage` describes the saved key, if any.
    func present(hasKey: Bool, usage: DeepLUsage?) {
        keyField.stringValue = ""
        forgetButton.isHidden = !hasKey
        setChecking(false)
        if hasKey {
            let saved = String(localized: "A key is saved. Paste another to replace it.", comment: "Key panel status")
            if let usage {
                setStatus(saved + " " + String(
                    localized: "This month: \(usage.short) characters.",
                    comment: "Key panel status: DeepL usage, e.g. 12k / 500k"
                ))
            } else {
                setStatus(saved)
            }
        } else {
            setStatus("")
        }
        window?.makeFirstResponder(keyField)
    }

    func setStatus(_ text: String, isError: Bool = false) {
        statusLabel.stringValue = text
        statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
    }

    func setChecking(_ checking: Bool) {
        // Hidden, not just stopped: a stopped spinner still takes its place.
        spinner.isHidden = !checking
        if checking { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        keyField.isEnabled = !checking
        saveButton.isEnabled = !checking
    }

    @objc private func submit() {
        onSubmit?(keyField.stringValue)
    }

    @objc private func forget() {
        onForget?()
    }

    @objc private func cancel() {
        onCancel?()
    }

    @objc private func openKeysPage() {
        NSWorkspace.shared.open(Self.keysPage)
    }
}
