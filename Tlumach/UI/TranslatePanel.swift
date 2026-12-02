import AppKit

/// The floating overlay window. A non-activating panel takes keyboard focus
/// without making Tlumach the active app, so the app you came from stays
/// frontmost and gets its focus back as soon as the panel goes away.
@MainActor
final class TranslatePanel: NSPanel {
    /// Sees every key press before the focused view does; returns true when
    /// it handled the event. Text views would otherwise swallow Esc
    /// (`complete:`) and ⌘↩.
    var keyHandler: ((NSEvent) -> Bool)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 380),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )

        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        // Only the red close button; it hides the panel like Esc does.
        for button: NSWindow.ButtonType in [.miniaturizeButton, .zoomButton] {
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
        if event.type == .keyDown, keyHandler?(event) == true {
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
