import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItemController = StatusItemController(
            onOpen: { [weak self] in self?.openPanel() }
        )
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    private func openPanel() {
        // Stage 1: show the translation panel.
        NSLog("Tlumach: open panel requested")
    }
}
