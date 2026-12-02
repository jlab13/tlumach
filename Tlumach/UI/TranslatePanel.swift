import AppKit

/// The floating overlay window. A non-activating panel takes keyboard focus
/// without making Tlumach the active app, so the app you came from stays
/// frontmost and gets its focus back as soon as the panel goes away.
@MainActor
final class TranslatePanel: NSPanel {
    /// Called for a bare Esc press, before any text view sees it.
    var onEscape: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 380),
            styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )

        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        animationBehavior = .utilityWindow
        minSize = NSSize(width: 480, height: 220)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        // NSTextView turns Esc into `complete:`, so catch it here first.
        if event.type == .keyDown,
           event.keyCode == 53,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
           let onEscape {
            onEscape()
            return
        }
        super.sendEvent(event)
    }

    /// Centers the panel horizontally in the upper part of `screen`, the way
    /// Spotlight sits.
    func position(on screen: NSScreen) {
        let visible = screen.visibleFrame
        let size = frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.minY + visible.height * 0.62 - size.height / 2
        )
        setFrameOrigin(origin)
    }
}
