import AppKit

/// Owns the menu-bar icon and its menu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let onOpen: () -> Void

    init(onOpen: @escaping () -> Void) {
        self.onOpen = onOpen
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(
                systemSymbolName: "character.bubble",
                accessibilityDescription: "Tlumach"
            )
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Tlumach"
        }
        statusItem.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()

        let open = NSMenuItem(title: String(localized: "Open Tlumach", comment: "Menu item"), action: #selector(openPanel), keyEquivalent: "k")
        open.keyEquivalentModifierMask = [.option, .command]
        open.target = self
        menu.addItem(open)

        menu.addItem(.separator())

        let about = NSMenuItem(title: String(localized: "About Tlumach", comment: "Menu item"), action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        menu.addItem(
            NSMenuItem(title: String(localized: "Quit Tlumach", comment: "Menu item"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        )
        return menu
    }

    @objc private func openPanel() {
        onOpen()
    }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }
}
