import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var openHotkey: GlobalHotkey?
    private let selectionReader = SelectionReader()
    private let doubleCopy = DoubleCopyMonitor()
    private var accessWatcher: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panelController = PanelController()
        self.panelController = panelController
        let state = panelController.state

        statusItemController = StatusItemController(actions: .init(
            open: { panelController.show() },
            isDoubleCopyOn: { state.settings.doubleCopy },
            toggleDoubleCopy: { [weak self] in
                state.setDoubleCopy(!state.settings.doubleCopy)
                self?.updateDoubleCopy()
            },
            requestAccess: { AccessibilityAccess.request() }
        ))

        openHotkey = GlobalHotkey(keyCode: kVK_ANSI_K, modifiers: [.option, .command]) { [weak self] in
            self?.hotkeyPressed()
        }
        if openHotkey == nil {
            NSLog("Tlumach: ⌥⌘K is taken by another app; open the panel from the menu bar")
        }

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        doubleCopy.onDoubleCopy = { text in panelController.show(text: text) }
        updateDoubleCopy()
        accessWatcher = AccessibilityAccess.observe { [weak self] _ in
            self?.updateDoubleCopy()
            self?.panelController?.updateAccessHint()
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// ⌥⌘K: closes the panel, or opens it on the text selected in the
    /// frontmost app. The selection is read before the panel takes focus.
    private func hotkeyPressed() {
        guard let panelController else { return }
        if panelController.isVisible {
            panelController.toggle()
            return
        }
        let reader = selectionReader
        Task {
            let text = await reader.selectedText()
            panelController.show(text: text)
        }
    }

    /// Services → "Translate with Tlumach": the system hands over the
    /// selected text, so this works without the Accessibility permission.
    @objc(translateService:userData:error:)
    func translateService(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        Log.input.debug("service invoked, types: \(pasteboard.types?.map(\.rawValue) ?? [], privacy: .public)")
        guard let text = pasteboard.string(forType: .string), !text.allSatisfy(\.isWhitespace) else {
            error.pointee = String(localized: "No text to translate.", comment: "Services error") as NSString
            return
        }
        panelController?.show(text: text)
    }

    /// The ⌘C+C monitor runs while it is switched on and permitted.
    private func updateDoubleCopy() {
        let wanted = panelController?.state.settings.doubleCopy ?? false
        if wanted && AccessibilityAccess.isGranted {
            doubleCopy.start()
        } else {
            doubleCopy.stop()
        }
    }
}
