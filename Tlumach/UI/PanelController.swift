import AppKit

/// Shows, hides and toggles the overlay, and turns user actions into
/// changes of `PanelState` and translations.
@MainActor
final class PanelController: NSObject, NSWindowDelegate, NSTextViewDelegate {
    /// Quiet time after the last keystroke before translate-while-typing fires.
    static let typingPause = Duration.milliseconds(600)

    private let panel = TranslatePanel()
    private let content = TranslateViewController()
    let state: PanelState
    private let translator: Translator
    /// The pending or running translation; replaced by each new one.
    private var translation: Task<Void, Never>?
    /// The texts of the last finished translation, to tell whether the
    /// result pane still matches the source pane.
    private var lastTranslation: (source: String, result: String)?
    /// The app that was frontmost before the panel appeared, if Tlumach had
    /// to become active (e.g. after the About window) and must hand focus back.
    private var previousApp: NSRunningApplication?

    var isVisible: Bool { panel.isVisible }

    init(state: PanelState = PanelState(), translator: Translator = Translator()) {
        self.state = state
        self.translator = translator
        super.init()
        panel.contentViewController = content
        panel.setContentSize(NSSize(width: 760, height: 380))
        panel.delegate = self
        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }

        content.swapButton.target = self
        content.swapButton.action = #selector(swapLanguages)
        content.sourceChip.target = self
        content.sourceChip.action = #selector(pickSource)
        content.targetChip.target = self
        content.targetChip.action = #selector(pickTarget)
        content.engineChip.target = self
        content.engineChip.action = #selector(switchEngine)
        content.picker.onPick = { [weak self] side, code in self?.pick(side, code: code) }
        content.accessButton.target = self
        content.accessButton.action = #selector(requestAccessibility)
        content.sourceTextView.delegate = self

        state.onChange = { [weak self] in self?.render() }
        render()
    }

    func toggle() {
        if panel.isVisible && panel.isKeyWindow {
            hide()
        } else {
            show()
        }
    }

    /// Opens the panel on freshly selected or copied `text` and translates
    /// it right away; nil or blank text opens the panel as it was left.
    func show(text: String?) {
        guard let text, !text.allSatisfy(\.isWhitespace) else {
            show()
            return
        }
        let unchanged = text == content.sourceTextView.string && lastTranslation?.source == text
        if !unchanged {
            content.sourceTextView.string = text
            content.targetTextView.string = ""
            state.clearResultInfo()
        }
        show()
        if !unchanged { translateNow() }
    }

    func show() {
        updateAccessHint()
        if !panel.isVisible {
            let frontmost = NSWorkspace.shared.frontmostApplication
            previousApp = frontmost == .current ? nil : frontmost
            panel.position(on: Self.screenUnderMouse())
        }
        let reopening = !panel.isVisible
        panel.makeKeyAndOrderFront(nil)
        content.focusSource()
        if reopening {
            // Typing replaces the previous text; arrows keep it.
            content.sourceTextView.selectAll(nil)
        }
    }

    /// Hides the panel. Both panes keep their text (in memory only) until
    /// the next open; a translation in flight still lands in them.
    func hide() {
        guard panel.isVisible else { return }
        content.hidePicker()
        content.hideHelp()
        panel.orderOut(nil)
        if NSApp.isActive, let previousApp {
            previousApp.activate()
        }
        previousApp = nil
    }

    // MARK: - Keys

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let command = PanelCommand(event: event) else {
            // Plain typing goes to the panes, unless the shortcut list covers them.
            return content.isHelpShown
        }

        if content.isHelpShown {
            if command == .escape || command == .help { content.hideHelp() }
            return true
        }

        if content.isPickerShown {
            switch command {
            case .escape: content.hidePicker()
            case .pickSource, .focusSource: content.picker.setSide(.source)
            case .pickTarget, .focusTarget: content.picker.setSide(.target)
            case .nextPane: content.picker.toggleSide()
            case .edit(let action): return NSApp.sendAction(action, to: nil, from: panel)
            default: break
            }
            return true
        }

        perform(command)
        return true
    }

    private func perform(_ command: PanelCommand) {
        switch command {
        case .escape: hide()
        case .translateNow: translateNow()
        case .swap: swapLanguages()
        case .pickSource: pickSource()
        case .pickTarget: pickTarget()
        case .focusSource: content.focusSource()
        case .focusTarget: content.focusTarget()
        case .nextPane: content.focusOtherPane()
        case .copyTranslation: copyTranslation()
        case .translateClipboard: translateClipboard()
        case .clear: clearPanes()
        case .toggleAutoTranslate: toggleAutoTranslate()
        case .switchEngine: switchEngine()
        case .help: content.toggleHelp()
        case .edit(let action): NSApp.sendAction(action, to: nil, from: panel)
        }
    }

    // MARK: - Translation

    func textDidChange(_ notification: Notification) {
        let text = content.sourceTextView.string
        if text.allSatisfy(\.isWhitespace) {
            cancelTranslation()
            lastTranslation = nil
            content.targetTextView.string = ""
            content.statusMessage = nil
            state.clearResultInfo()
            return
        }
        guard state.settings.autoTranslate else { return }
        translate(after: Self.typingPause)
    }

    /// Translates the source pane right away, dropping any pending pause.
    func translateNow() {
        translate(after: nil)
    }

    private func translate(after pause: Duration?) {
        cancelTranslation()
        let text = content.sourceTextView.string
        guard !text.allSatisfy(\.isWhitespace) else { return }

        let settings = state.settings
        let request = TranslationRequest(
            text: text,
            from: settings.source,
            to: settings.target,
            engine: settings.engine,
            retarget: settings.source == Language.autoCode ? Language.alternate(for: settings.target) : nil
        )
        let translator = translator

        translation = Task { [weak self] in
            if let pause {
                do { try await Task.sleep(for: pause) } catch { return }
            }
            self?.content.statusMessage = String(localized: "translating…", comment: "Status line")
            do {
                let result = try await translator.translate(request)
                self?.display(result, for: request)
            } catch is CancellationError {
                // A newer request or Esc took over; it owns the status line.
            } catch let error as TranslationError {
                self?.content.statusMessage = Self.describe(error)
            } catch {
                self?.content.statusMessage = error.localizedDescription
            }
        }
    }

    private func cancelTranslation() {
        translation?.cancel()
        translation = nil
    }

    private func display(_ result: TranslationResult, for request: TranslationRequest) {
        content.targetTextView.string = result.text
        lastTranslation = (request.text, result.text)
        state.detected = request.from == Language.autoCode ? result.detected : nil
        state.retarget = result.retargeted
        content.statusMessage = Self.describe(result)
    }

    // MARK: - Actions

    /// Swaps the languages. When the result pane holds a real, current
    /// translation of the source pane, the panes just trade places and no
    /// request is needed; otherwise the source is translated afresh.
    @objc func swapLanguages() {
        cancelTranslation()
        state.swapLanguages()
        let source = content.sourceTextView.string
        let result = content.targetTextView.string
        if Self.canExchangePanes(source: source, result: result, last: lastTranslation) {
            content.sourceTextView.string = result
            content.targetTextView.string = source
            lastTranslation = (result, source)
            content.statusMessage = String(localized: "swapped", comment: "Status line: panes swapped")
        } else if !source.allSatisfy(\.isWhitespace) {
            translateNow()
        }
    }

    /// Whether the result pane is a translation of exactly this source text
    /// and actually differs from it: text the engine handed back unchanged
    /// (written in the "target" language already) must be translated again.
    static func canExchangePanes(
        source: String, result: String, last: (source: String, result: String)?
    ) -> Bool {
        guard let last, last.source == source, last.result == result else { return false }
        let trimmedResult = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmedResult.isEmpty
            && trimmedResult != source.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @objc func requestAccessibility() {
        AccessibilityAccess.request()
    }

    /// Shows or hides the "allow reading selected text" button.
    func updateAccessHint() {
        content.isAccessHintVisible = !AccessibilityAccess.isGranted
    }

    @objc func pickSource() {
        content.showPicker(side: .source, state: state)
    }

    @objc func pickTarget() {
        content.showPicker(side: .target, state: state)
    }

    private func pick(_ side: PickerSide, code: String) {
        let before = state.settings
        switch side {
        case .source: state.setSource(code)
        case .target: state.setTarget(code)
        }
        content.hidePicker()
        if state.settings != before { retranslate() }
    }

    func copyTranslation() {
        let result = content.targetTextView.string
        guard !result.allSatisfy(\.isWhitespace) else {
            content.statusMessage = String(localized: "nothing to copy", comment: "Status line")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
        content.statusMessage = String(localized: "copied", comment: "Status line: translation copied")
    }

    func translateClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.allSatisfy(\.isWhitespace)
        else {
            content.statusMessage = String(localized: "clipboard has no text", comment: "Status line")
            return
        }
        content.sourceTextView.string = text
        content.focusSource()
        translateNow()
    }

    func clearPanes() {
        cancelTranslation()
        lastTranslation = nil
        content.reset()
        state.clearResultInfo()
        content.focusSource()
    }

    func toggleAutoTranslate() {
        state.toggleAutoTranslate()
        let on = state.settings.autoTranslate
        content.statusMessage = on
            ? String(localized: "translate while typing: on", comment: "Status line")
            : String(localized: "translate while typing: off", comment: "Status line")
        if on { retranslate() }
    }

    /// Engines ⌘E cycles through. DeepL joins once it has a key (stage 6).
    static let switchableEngines: [EngineID] = [.google, .mymemory]

    @objc func switchEngine() {
        let engines = Self.switchableEngines
        let index = engines.firstIndex(of: state.settings.engine) ?? -1
        let next = engines[(index + 1) % engines.count]
        state.setEngine(next)
        content.statusMessage = String(localized: "engine: \(next.title)", comment: "Status line: engine switched")
        retranslate()
    }

    /// Translates the source again after the pair or engine changed, if
    /// there is anything to translate.
    private func retranslate() {
        guard !content.sourceTextView.string.allSatisfy(\.isWhitespace) else { return }
        translateNow()
    }

    private func render() {
        content.render(state)
    }

    // MARK: - Status line

    static func describe(_ result: TranslationResult) -> String {
        var parts: [String] = []
        if let retargeted = result.retargeted,
           let from = result.detected.flatMap(Language.byCode),
           let to = Language.byCode(retargeted) {
            parts.append(String(
                localized: "already \(from.chip) → \(to.chip)",
                comment: "Status line: text was in the target language already, translated into another"
            ))
        }
        if let engine = result.engine {
            parts.append(engine.title)
        }
        for skip in result.skipped {
            parts.append("\(skip.engine.title): \(skip.reason.message)")
        }
        return parts.joined(separator: " · ")
    }

    static func describe(_ error: TranslationError) -> String {
        guard case .noEngine(let skipped) = error, !skipped.isEmpty else { return error.message }
        let reasons = skipped.map { "\($0.engine.title): \($0.reason.message)" }.joined(separator: ", ")
        return "\(error.message) (\(reasons))"
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // The help popover takes the key focus for itself; that is not a
        // click elsewhere.
        if content.isAccessHelpShown { return }
        // Clicking elsewhere dismisses the overlay, like Spotlight.
        hide()
    }

    private static func screenUnderMouse() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }
}
