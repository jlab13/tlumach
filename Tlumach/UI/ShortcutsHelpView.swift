import AppKit

/// The panel's keyboard shortcuts, as shown by F1.
enum Shortcuts {
    static var all: [(keys: String, action: String)] {
        [
            ("⌥⌘K", String(localized: "open the panel on the selected text / close it", comment: "Shortcut list")),
            ("⌘C+C", String(localized: "in any app: copy and translate", comment: "Shortcut list: the double-copy gesture")),
            ("⌘↩", String(localized: "translate now", comment: "Shortcut list")),
            ("⌘S", String(localized: "swap languages and panes", comment: "Shortcut list")),
            ("⌘L", String(localized: "pick the source language", comment: "Shortcut list")),
            ("⌘⇧L", String(localized: "pick the target language", comment: "Shortcut list")),
            ("⌘1 / ⌘2", String(localized: "focus the source / translation pane", comment: "Shortcut list")),
            ("⌘⇧C", String(localized: "copy the translation", comment: "Shortcut list")),
            ("⌘⇧V", String(localized: "translate the clipboard", comment: "Shortcut list")),
            ("⌘⇧X", String(localized: "clear both panes", comment: "Shortcut list")),
            ("⌘P", String(localized: "translate while typing on / off", comment: "Shortcut list")),
            ("⌘E", String(localized: "switch engine", comment: "Shortcut list")),
            ("Tab / ⇧Tab", String(localized: "move between panes", comment: "Shortcut list")),
            (String(localized: "F1 or ⌘/", comment: "Shortcut list keys"),
             String(localized: "show this list", comment: "Shortcut list")),
            ("Esc", String(localized: "close the picker or this list, then the panel", comment: "Shortcut list")),
        ]
    }
}

/// The F1 overlay: a two-column list of shortcuts.
@MainActor
final class ShortcutsHelpView: NSVisualEffectView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 10

        let rows = Shortcuts.all.map { entry -> [NSView] in
            let keys = NSTextField(labelWithString: entry.keys)
            keys.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            keys.alignment = .right
            let action = NSTextField(labelWithString: entry.action)
            action.font = .systemFont(ofSize: 12)
            action.textColor = .secondaryLabelColor
            return [keys, action]
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 3
        grid.columnSpacing = 14
        grid.column(at: 0).xPlacement = .trailing

        let title = NSTextField(labelWithString: String(localized: "Keyboard shortcuts", comment: "Shortcut list title"))
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let footer = NSTextField(labelWithString: String(localized: "F1 or Esc hides this list", comment: "Shortcut list footer"))
        footer.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        footer.textColor = .tertiaryLabelColor

        let stack = NSStackView(views: [title, grid, footer])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 8),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
