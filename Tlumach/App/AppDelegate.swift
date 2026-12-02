import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var openHotkey: GlobalHotkey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panelController = PanelController()
        self.panelController = panelController

        statusItemController = StatusItemController(
            onOpen: { panelController.show() }
        )

        openHotkey = GlobalHotkey(keyCode: kVK_ANSI_K, modifiers: [.option, .command]) {
            panelController.toggle()
        }
        if openHotkey == nil {
            NSLog("Tlumach: ⌥⌘K is taken by another app; open the panel from the menu bar")
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
