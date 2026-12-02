import AppKit

/// Shows, hides and toggles the overlay, and turns user actions into
/// changes of `PanelState`.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let panel = TranslatePanel()
    private let content = TranslateViewController()
    let state: PanelState
    /// The app that was frontmost before the panel appeared, if Tlumach had
    /// to become active (e.g. after the About window) and must hand focus back.
    private var previousApp: NSRunningApplication?

    var isVisible: Bool { panel.isVisible }

    init(state: PanelState = PanelState()) {
        self.state = state
        super.init()
        panel.contentViewController = content
        panel.setContentSize(NSSize(width: 760, height: 380))
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.hide() }

        content.swapButton.target = self
        content.swapButton.action = #selector(swapLanguages)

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
        panel.makeKeyAndOrderFront(nil)
        content.focusSource()
    }

    /// Hides the panel and clears both panes: the next open starts empty.
    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        content.reset()
        state.clearResultInfo()
        if NSApp.isActive, let previousApp {
            previousApp.activate()
        }
        previousApp = nil
    }

    // MARK: - Actions

    /// Swaps the languages; each pane already holds the other language's
    /// text, so the panes trade places too and no request is needed.
    @objc func swapLanguages() {
        state.swapLanguages()
        let source = content.sourceTextView.string
        let result = content.targetTextView.string
        if !result.allSatisfy(\.isWhitespace) {
            content.sourceTextView.string = result
            content.targetTextView.string = source
        }
    }

    private func render() {
        content.render(state)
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
