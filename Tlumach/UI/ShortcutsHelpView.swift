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
            ("⌘E", String(localized: "switch engine: Google / DeepL", comment: "Shortcut list")),
            ("⌘⇧E", String(localized: "set, replace or forget the DeepL key", comment: "Shortcut list")),
            ("Tab / ⇧Tab", String(localized: "move between panes", comment: "Shortcut list")),
            (String(localized: "F1 or ⌘/", comment: "Shortcut list keys"),
             String(localized: "show this list", comment: "Shortcut list")),
            ("Esc", String(localized: "close the picker or this list, then the panel", comment: "Shortcut list")),
        ]
    }
}

/// The F1 overlay: the shortcuts in two side-by-side columns, so the list
/// fits the panel's height.
@MainActor
final class ShortcutsHelpView: NSVisualEffectView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 10

        let entries = Shortcuts.all
        let half = (entries.count + 1) / 2
        let cells = entries.map { entry -> [NSView] in
            let keys = NSTextField(labelWithString: entry.keys)
            keys.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            keys.alignment = .right
            // Long descriptions wrap instead of pushing the columns apart.
            let action = NSTextField(wrappingLabelWithString: entry.action)
            action.font = .systemFont(ofSize: 12)
            action.textColor = .secondaryLabelColor
            action.preferredMaxLayoutWidth = 220
            action.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
            return [keys, action]
        }
        // Row i holds entry i on the left and entry i + half on the right.
        let rows = (0..<half).map { index -> [NSView] in
            let right = index + half < cells.count ? cells[index + half] : [NSGridCell.emptyContentView, NSGridCell.emptyContentView]
            return cells[index] + [NSGridCell.emptyContentView] + right
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 5
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 2).width = 16
        grid.column(at: 3).xPlacement = .trailing
        for row in 0..<grid.numberOfRows { grid.row(at: row).yPlacement = .top }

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
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
