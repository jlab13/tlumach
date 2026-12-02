import AppKit
import ApplicationServices

/// The Accessibility permission (Privacy & Security → Accessibility). Reading
/// another app's selection, posting ⌘C and watching for ⌘C+C all need it.
@MainActor
enum AccessibilityAccess {
    static var isGranted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt (once per app version, the system decides)
    /// and opens the settings pane where the switch lives.
    static func request() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            openSettings()
        }
    }

    static func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    /// Calls `onChange` whenever the permission flips. There is no
    /// notification for it, so the state is polled while the app runs.
    static func observe(every interval: Duration = .seconds(2), onChange: @escaping @MainActor (Bool) -> Void) -> Task<Void, Never> {
        Task { @MainActor in
            var last = isGranted
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                let now = isGranted
                if now != last {
                    last = now
                    onChange(now)
                }
            }
        }
    }
}
