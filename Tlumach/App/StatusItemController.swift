import AppKit

/// Owns the menu-bar icon and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    struct Actions {
        var open: () -> Void
        var isDoubleCopyOn: () -> Bool
        var toggleDoubleCopy: () -> Void
        var requestAccess: () -> Void
        var openHotkey: () -> Hotkey
        var openSettings: () -> Void
    }

    private let statusItem: NSStatusItem
    private let actions: Actions
    private var openItem: NSMenuItem?
    private var doubleCopyItem: NSMenuItem?
    private var accessItem: NSMenuItem?

    init(actions: Actions) {
        self.actions = actions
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
        menu.delegate = self

        let open = NSMenuItem(
            title: String(localized: "Open Tlumach", comment: "Menu item"),
            action: #selector(openPanel), keyEquivalent: "k"
        )
        open.keyEquivalentModifierMask = [.option, .command]
        open.target = self
        menu.addItem(open)
        openItem = open

        let doubleCopy = NSMenuItem(
            title: String(localized: "Translate on ⌘C+C", comment: "Menu item: toggle the double-copy gesture"),
            action: #selector(toggleDoubleCopy), keyEquivalent: ""
        )
        doubleCopy.target = self
        menu.addItem(doubleCopy)
        doubleCopyItem = doubleCopy

        let access = NSMenuItem(
            title: String(localized: "Allow Reading Selected Text…", comment: "Menu item: grant the Accessibility permission"),
            action: #selector(requestAccess), keyEquivalent: ""
        )
        access.target = self
        menu.addItem(access)
        accessItem = access

        menu.addItem(.separator())

        let settings = NSMenuItem(
            title: String(localized: "Settings…", comment: "Menu item"),
            action: #selector(openSettings), keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        let about = NSMenuItem(
            title: String(localized: "About Tlumach", comment: "Menu item"),
            action: #selector(showAbout), keyEquivalent: ""
        )
        about.target = self
        menu.addItem(about)

        menu.addItem(NSMenuItem(
            title: String(localized: "Quit Tlumach", comment: "Menu item"),
            action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        ))
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Show the current open-panel shortcut next to "Open Tlumach".
        let hotkey = actions.openHotkey()
        openItem?.keyEquivalent = hotkey.menuKeyEquivalent ?? ""
        openItem?.keyEquivalentModifierMask = hotkey.modifiers
        let granted = AccessibilityAccess.isGranted
        doubleCopyItem?.state = actions.isDoubleCopyOn() ? .on : .off
        // Without the permission the gesture can't be seen; say why.
        doubleCopyItem?.isEnabled = granted
        accessItem?.isHidden = granted
    }

    @objc private func openPanel() {
        actions.open()
    }

    @objc private func toggleDoubleCopy() {
        actions.toggleDoubleCopy()
    }

    @objc private func requestAccess() {
        actions.requestAccess()
    }

    @objc private func openSettings() {
        actions.openSettings()
    }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }
}
