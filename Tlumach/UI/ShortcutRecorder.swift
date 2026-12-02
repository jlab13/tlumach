import AppKit

/// A button that shows a shortcut and records a new one when clicked:
/// press the combination, or Esc to keep the old one.
@MainActor
final class ShortcutRecorder: NSButton {
    var hotkey: Hotkey {
        didSet { updateTitle() }
    }

    /// Offered a recorded shortcut; returns an error message to reject it.
    var onRecord: ((Hotkey) -> String?)?
    /// Recording started (true) or ended (false), so the live global
    /// shortcut can step aside meanwhile.
    var onRecordingChange: ((Bool) -> Void)?
    /// Explains a rejected combination.
    var onMessage: ((String?) -> Void)?

    private var monitor: Any?
    private(set) var isRecording = false

    init(hotkey: Hotkey) {
        self.hotkey = hotkey
        super.init(frame: .zero)
        bezelStyle = .push
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(toggleRecording)
        widthAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func toggleRecording() {
        isRecording ? stop() : start()
    }

    private func start() {
        isRecording = true
        onMessage?(nil)
        onRecordingChange?(true)
        updateTitle()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            self.handle(event)
            return nil // swallow: the keys are being recorded, not typed
        }
    }

    func stop() {
        guard isRecording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        onRecordingChange?(false)
        updateTitle()
    }

    private func handle(_ event: NSEvent) {
        let candidate = Hotkey(event: event)
        if candidate.modifiers.isEmpty && event.keyCode == 53 { // Esc
            stop()
            return
        }
        guard candidate.isValidGlobal else {
            NSSound.beep()
            onMessage?(String(
                localized: "Use at least one of ⌘, ⌥ or ⌃.",
                comment: "Shortcut recorder: the combination needs a modifier"
            ))
            return
        }
        if let error = onRecord?(candidate) {
            NSSound.beep()
            onMessage?(error)
            return
        }
        hotkey = candidate
        stop()
    }

    private func updateTitle() {
        title = isRecording
            ? String(localized: "Type the shortcut…", comment: "Shortcut recorder while recording")
            : hotkey.displayString
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stop() }
        super.viewWillMove(toWindow: newWindow)
    }
}
