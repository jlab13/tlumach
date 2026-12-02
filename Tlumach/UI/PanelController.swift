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
    private var translator: Translator
    private let transport: any HTTPTransport
    private let keychain: KeychainStore
    /// The saved DeepL API key; DeepL takes part only while there is one.
    private var deepLKey: String?
    /// This month's DeepL usage, read when the panel opens (spends no quota).
    private var deepLUsage: DeepLUsage?
    /// A key check or usage read in flight.
    private var deepLRequest: Task<Void, Never>?
    /// The pending or running translation; replaced by each new one.
    private var translation: Task<Void, Never>?
    /// The texts of the last finished translation, to tell whether the
    /// result pane still matches the source pane.
    private var lastTranslation: (source: String, result: String)?
    /// The app that was frontmost before the panel appeared, if Tlumach had
    /// to become active (e.g. after the About window) and must hand focus back.
    private var previousApp: NSRunningApplication?

    var isVisible: Bool { panel.isVisible }

    init(
        state: PanelState = PanelState(),
        transport: any HTTPTransport = URLSessionTransport(),
        keychain: KeychainStore = .deepLKey
    ) {
        self.state = state
        self.transport = transport
        self.keychain = keychain
        let key = keychain.read()
        deepLKey = key
        translator = Self.makeTranslator(transport: transport, deepLKey: key)
        super.init()
        // DeepL can't stay the chosen engine once its key is gone.
        if state.settings.engine == .deepl && key == nil {
            state.setEngine(.google)
        }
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
        content.enginePopup.target = self
        content.enginePopup.action = #selector(engineMenuChosen)
        content.picker.onPick = { [weak self] side, code in self?.pick(side, code: code) }
        content.accessButton.target = self
        content.accessButton.action = #selector(requestAccessibility)
        content.keyPanel.onSubmit = { [weak self] key in self?.submitDeepLKey(key) }
        content.keyPanel.onForget = { [weak self] in self?.forgetDeepLKey() }
        content.keyPanel.onCancel = { [weak self] in self?.closeKeyPanel() }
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
        show(selectingText: false)
        // Text that just arrived is for reading: caret at its start, nothing
        // highlighted, the beginning in view.
        let source: NSTextView = content.sourceTextView
        source.setSelectedRange(NSRange(location: 0, length: 0))
        source.scrollRangeToVisible(NSRange(location: 0, length: 0))
        if !unchanged { translateNow() }
    }

    func show() {
        show(selectingText: true)
    }

    /// - Parameter selectingText: on reopening, select the text left in the
    ///   source pane so typing replaces it (arrows keep it).
    private func show(selectingText: Bool) {
        Log.panel.debug("show (visible: \(self.panel.isVisible), key: \(self.panel.isKeyWindow))")
        updateAccessHint()
        if !panel.isVisible { refreshDeepLUsage() }
        if !panel.isVisible {
            let frontmost = NSWorkspace.shared.frontmostApplication
            previousApp = frontmost == .current ? nil : frontmost
            panel.position(on: Self.screenUnderMouse())
        }
        let reopening = !panel.isVisible
        panel.makeKeyAndOrderFront(nil)
        content.focusSource()
        if reopening && selectingText {
            content.sourceTextView.selectAll(nil)
        }
    }

    /// Hides the panel. Both panes keep their text (in memory only) until
    /// the next open; a translation in flight still lands in them.
    func hide() {
        guard panel.isVisible else { return }
        Log.panel.debug("hide")
        content.hidePicker()
        content.hideHelp()
        closeKeyPanel()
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

        if content.isKeyPanelShown {
            switch command {
            case .escape: closeKeyPanel()
            case .edit(let action): return NSApp.sendAction(action, to: nil, from: panel)
            default: break
            }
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
        case .deepLKey: openKeyPanel()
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

    /// ⌘E: Google ↔ DeepL. Choosing DeepL without a key asks for one, and
    /// DeepL becomes the engine only once DeepL has accepted that key.
    @objc func switchEngine() {
        if state.settings.engine == .deepl {
            select(.google)
        } else if deepLKey == nil {
            openKeyPanel()
        } else {
            select(.deepl)
            refreshDeepLUsage()
        }
    }

    /// A pick from the engine pop-up menu.
    @objc private func engineMenuChosen() {
        let chosen = content.chosenEngine
        // The menu shows the chosen item until told otherwise; the choice
        // only sticks once it is the engine (DeepL may still need a key).
        render()
        switch chosen {
        case nil:
            openKeyPanel()
        case .deepl? where deepLKey == nil:
            openKeyPanel()
        case let engine? where engine != state.settings.engine:
            select(engine)
            if engine == .deepl { refreshDeepLUsage() }
        default:
            break
        }
    }

    private func select(_ engine: EngineID) {
        state.setEngine(engine)
        content.statusMessage = String(localized: "engine: \(engine.title)", comment: "Status line: engine switched")
        retranslate()
    }

    // MARK: - DeepL key

    @objc func openKeyPanel() {
        content.showKeyPanel(hasKey: deepLKey != nil, usage: deepLUsage)
    }

    private func closeKeyPanel() {
        deepLRequest?.cancel()
        deepLRequest = nil
        content.hideKeyPanel()
    }

    /// Checks a pasted key against /v2/usage, which spends no quota, and
    /// keeps it only when DeepL accepts it.
    private func submitDeepLKey(_ raw: String) {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.contains(where: \.isWhitespace) else {
            content.keyPanel.setStatus(
                String(localized: "Paste the whole key from deepl.com/your-account/keys.", comment: "Key panel error"),
                isError: true
            )
            return
        }
        content.keyPanel.setChecking(true)
        content.keyPanel.setStatus(String(localized: "Checking the key with DeepL…", comment: "Key panel status"))

        let transport = transport
        deepLRequest?.cancel()
        deepLRequest = Task { [weak self] in
            do {
                let usage = try await DeepLAPI.usage(key: key, transport: transport)
                self?.keyAccepted(key, usage: usage)
            } catch is CancellationError {
                return
            } catch {
                let reason = (error as? EngineFailure)?.message ?? error.localizedDescription
                self?.content.keyPanel.setChecking(false)
                self?.content.keyPanel.setStatus("DeepL: \(reason)", isError: true)
            }
        }
    }

    private func keyAccepted(_ key: String, usage: DeepLUsage) {
        content.keyPanel.setChecking(false)
        guard keychain.save(key) else {
            content.keyPanel.setStatus(
                String(localized: "The key is valid but could not be saved in the keychain.", comment: "Key panel error"),
                isError: true
            )
            return
        }
        deepLKey = key
        deepLUsage = usage
        translator = Self.makeTranslator(transport: transport, deepLKey: key)
        closeKeyPanel()
        if state.settings.engine == .deepl {
            content.statusMessage = String(localized: "DeepL key saved", comment: "Status line")
            render()
            retranslate()
        } else {
            select(.deepl)
        }
    }

    private func forgetDeepLKey() {
        keychain.delete()
        deepLKey = nil
        deepLUsage = nil
        translator = Self.makeTranslator(transport: transport, deepLKey: nil)
        closeKeyPanel()
        if state.settings.engine == .deepl {
            select(.google)
        }
        render()
        content.statusMessage = String(localized: "DeepL key forgotten", comment: "Status line")
    }

    /// Reads this month's usage for the engine chip; spends no quota.
    private func refreshDeepLUsage() {
        guard let key = deepLKey, state.settings.engine == .deepl else { return }
        let transport = transport
        Task { [weak self] in
            guard let usage = try? await DeepLAPI.usage(key: key, transport: transport),
                  let self, self.deepLKey == key
            else { return }
            self.deepLUsage = usage
            self.render()
        }
    }

    static func makeTranslator(transport: any HTTPTransport, deepLKey: String?) -> Translator {
        var engines: [any TranslationEngine] = [GoogleEngine(), MyMemoryEngine()]
        if let deepLKey { engines.append(DeepLEngine(key: deepLKey)) }
        return Translator(transport: transport, engines: engines)
    }

    /// Translates the source again after the pair or engine changed, if
    /// there is anything to translate.
    private func retranslate() {
        guard !content.sourceTextView.string.allSatisfy(\.isWhitespace) else { return }
        translateNow()
    }

    private func render() {
        content.render(state)
        content.updateEngineMenu(selected: state.settings.engine, hasDeepLKey: deepLKey != nil, usage: deepLUsage)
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

    /// The red close button hides the panel (keeping its text) instead of
    /// closing the window.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    func windowDidResignKey(_ notification: Notification) {
        // The help popover takes the key focus for itself; that is not a
        // click elsewhere.
        if content.isAccessHelpShown { return }
        Log.panel.debug("resigned key, new key window: \(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "none", privacy: .public)")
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
