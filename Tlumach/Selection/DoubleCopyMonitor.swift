import AppKit

/// Recognizes ⌘C pressed twice in quick succession.
struct DoubleCopyDetector {
    /// Longest gap between the two presses.
    var interval: TimeInterval = 0.4
    private var lastPress: TimeInterval?

    init(interval: TimeInterval = 0.4) {
        self.interval = interval
    }

    /// Registers a ⌘C at `time` (seconds, any monotonic clock); true when it
    /// completes a double press. A third quick press starts a new pair.
    mutating func register(at time: TimeInterval) -> Bool {
        if let lastPress, time - lastPress <= interval, time >= lastPress {
            self.lastPress = nil
            return true
        }
        lastPress = time
        return false
    }

    /// Anything other than ⌘C in between breaks the pair.
    mutating func reset() {
        lastPress = nil
    }

    /// Whether `event` is a bare ⌘C (any layout), not held down.
    static func isCopy(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, !event.isARepeat else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        return modifiers == [.command] && PanelCommand.latinKey(for: event) == "c"
    }
}

/// Watches every app for ⌘C+C and hands over the copied text. Listens
/// only: the keystrokes still reach the app, so copying works as usual.
/// Needs the Accessibility permission; without it the system delivers no
/// events, so `start()` is called again once the permission is granted.
@MainActor
final class DoubleCopyMonitor {
    var onDoubleCopy: ((String) -> Void)?
    var pasteboard: NSPasteboard = .general

    private var detector = DoubleCopyDetector()
    private var monitor: Any?
    private var countAtFirstPress = 0

    var isRunning: Bool { monitor != nil }

    func start() {
        stop()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        detector.reset()
    }

    private func handle(_ event: NSEvent) {
        guard DoubleCopyDetector.isCopy(event) else {
            if !event.isARepeat { detector.reset() }
            return
        }
        guard detector.register(at: event.timestamp) else {
            // First press: remember the clipboard before the app copies.
            countAtFirstPress = pasteboard.changeCount
            return
        }

        let before = countAtFirstPress
        Task { [weak self] in
            guard let self else { return }
            // The app copies after the event is delivered; wait for a copy
            // made during the gesture. None means nothing was selected, and
            // the old clipboard must not be translated instead.
            let clock = ContinuousClock()
            let deadline = clock.now + .milliseconds(300)
            while pasteboard.changeCount == before, clock.now < deadline {
                try? await Task.sleep(for: .milliseconds(10))
            }
            guard pasteboard.changeCount != before,
                  let text = pasteboard.string(forType: .string),
                  !text.allSatisfy(\.isWhitespace)
            else { return }
            onDoubleCopy?(text)
        }
    }
}
