import AppKit

enum PickerSide: Sendable {
    case source
    case target

    var other: PickerSide { self == .source ? .target : .source }
}

/// The language picker, laid over the panes. Type to filter (code, English
/// or native name), ↑/↓ to choose, ↩ to apply, Tab to switch between the
/// source and target side. Esc is handled by the panel.
@MainActor
final class LanguagePickerView: NSVisualEffectView, NSTableViewDataSource, NSTableViewDelegate,
    NSSearchFieldDelegate
{
    var onPick: ((PickerSide, String) -> Void)?

    private(set) var side: PickerSide = .target
    private var current: [PickerSide: String] = [:]
    private(set) var results: [Language] = []

    private let sideControl = NSSegmentedControl()
    let filterField = NSSearchField()
    private let table = NSTableView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 10

        sideControl.segmentCount = 2
        sideControl.setLabel(String(localized: "Source  ⌘1", comment: "Picker side"), forSegment: 0)
        sideControl.setLabel(String(localized: "Target  ⌘2", comment: "Picker side"), forSegment: 1)
        sideControl.trackingMode = .selectOne
        sideControl.controlSize = .small
        sideControl.refusesFirstResponder = true
        sideControl.target = self
        sideControl.action = #selector(sideClicked)

        filterField.placeholderString = String(localized: "Filter languages", comment: "Picker search placeholder")
        filterField.delegate = self
        filterField.sendsSearchStringImmediately = true

        let column = NSTableColumn(identifier: .init("language"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 24
        table.style = .plain
        table.backgroundColor = .clear
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(apply)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        let top = NSStackView(views: [sideControl, filterField])
        top.orientation = .horizontal
        top.spacing = 10

        let stack = NSStackView(views: [top, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.distribution = .fill
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Opens on `side`, with the current pair preselected and an empty filter.
    func present(side: PickerSide, source: String, target: String) {
        current = [.source: source, .target: target]
        filterField.stringValue = ""
        setSide(side)
        window?.makeFirstResponder(filterField)
    }

    func setSide(_ side: PickerSide) {
        self.side = side
        sideControl.selectedSegment = side == .source ? 0 : 1
        reload(selecting: current[side])
    }

    func toggleSide() {
        setSide(side.other)
    }

    /// Moves the highlight by `delta` rows, clamped to the list.
    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        let row = max(0, min(results.count - 1, table.selectedRow + delta))
        select(row: row)
    }

    var selectedLanguage: Language? {
        results.indices.contains(table.selectedRow) ? results[table.selectedRow] : nil
    }

    @objc func apply() {
        guard let language = selectedLanguage else { return }
        onPick?(side, language.code)
    }

    // MARK: - Filtering

    private func reload(selecting code: String?) {
        // Auto can only ever be a source.
        results = Language.search(filterField.stringValue)
            .filter { side == .source || $0.code != Language.autoCode }
        table.reloadData()
        let row = code.flatMap { code in results.firstIndex { $0.code == code } } ?? 0
        select(row: results.isEmpty ? -1 : row)
    }

    private func select(row: Int) {
        guard row >= 0 else {
            table.deselectAll(nil)
            return
        }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    @objc private func sideClicked() {
        setSide(sideControl.selectedSegment == 0 ? .source : .target)
        window?.makeFirstResponder(filterField)
    }

    func controlTextDidChange(_ obj: Notification) {
        // While filtering, the best match is on top; with no filter, the
        // current language is.
        reload(selecting: filterField.stringValue.isEmpty ? current[side] : nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1)
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1)
        case #selector(NSResponder.pageUp(_:)), #selector(NSResponder.scrollPageUp(_:)): moveSelection(by: -8)
        case #selector(NSResponder.pageDown(_:)), #selector(NSResponder.scrollPageDown(_:)): moveSelection(by: 8)
        case #selector(NSResponder.insertNewline(_:)): apply()
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): toggleSide()
        default: return false
        }
        return true
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        EmphasizedRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("cell")
        let label = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTextField)
            ?? {
                let field = NSTextField(labelWithString: "")
                field.identifier = id
                field.lineBreakMode = .byTruncatingTail
                return field
            }()
        let language = results[row]
        let text = NSMutableAttributedString(
            string: language.displayName,
            attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]
        )
        var detail = language.native == language.displayName ? "" : "  \(language.native)"
        if language.code != Language.autoCode { detail += "  \(language.code)" }
        text.append(NSAttributedString(
            string: detail,
            attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]
        ))
        label.attributedStringValue = text
        return label
    }
}

/// Keeps the highlight in the accent color: the filter field, not the
/// table, holds the focus while the picker is open.
private final class EmphasizedRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}
