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

    func show() {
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
        panel.orderOut(nil)
        if NSApp.isActive, let previousApp {
            previousApp.activate()
        }
        previousApp = nil
    }

    // MARK: - Keys

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch (event.keyCode, modifiers) {
        case (53, []): // Esc
            hide()
            return true
        case (36, [.command]), (76, [.command]): // ⌘↩, ⌘ keypad Enter
            translateNow()
            return true
        default:
            return performEditShortcut(event, modifiers: modifiers)
        }
    }

    /// ⌘X/C/V/A/Z and ⇧⌘Z. An agent app has no Edit menu to turn them into
    /// actions, so they are sent to the focused text view from here.
    private func performEditShortcut(_ event: NSEvent, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard modifiers == [.command] || modifiers == [.command, .shift],
              let key = Self.latinKey(for: event)
        else { return false }

        let action: Selector? = switch (key, modifiers == [.command]) {
        case ("x", true): #selector(NSText.cut(_:))
        case ("c", true): #selector(NSText.copy(_:))
        case ("v", true): #selector(NSText.paste(_:))
        case ("a", true): #selector(NSText.selectAll(_:))
        case ("z", true): Selector(("undo:"))
        case ("z", false): Selector(("redo:"))
        default: nil
        }
        guard let action else { return false }
        return NSApp.sendAction(action, to: nil, from: panel)
    }

    /// The letter a ⌘-shortcut means. Layouts like Ukrainian type Latin
    /// letters while ⌘ is held; when one doesn't, the US key position decides.
    static func latinKey(for event: NSEvent) -> String? {
        if let typed = event.characters?.lowercased(), typed.count == 1,
           let scalar = typed.unicodeScalars.first, scalar.isASCII, scalar.properties.isAlphabetic {
            return typed
        }
        let ansi: [UInt16: String] = [0: "a", 6: "z", 7: "x", 8: "c", 9: "v"]
        return ansi[event.keyCode]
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
            self?.content.statusMessage = "translating…"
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
            content.statusMessage = "swapped"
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

    private func render() {
        content.render(state)
    }

    // MARK: - Status line

    static func describe(_ result: TranslationResult) -> String {
        var parts: [String] = []
        if let retargeted = result.retargeted,
           let from = result.detected.flatMap(Language.byCode),
           let to = Language.byCode(retargeted) {
            parts.append("already \(from.chip) → \(to.chip)")
        }
        if let engine = result.engine {
            parts.append(engine.title)
        }
        for skip in result.skipped {
            parts.append("\(skip.engine.title): \(skip.reason)")
        }
        return parts.joined(separator: " · ")
    }

    static func describe(_ error: TranslationError) -> String {
        guard case .noEngine(let skipped) = error, !skipped.isEmpty else { return error.message }
        let reasons = skipped.map { "\($0.engine.title): \($0.reason)" }.joined(separator: ", ")
        return "\(error.message) (\(reasons))"
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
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
