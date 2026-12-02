import ServiceManagement

/// Launch at login, through the system's login items.
@MainActor
enum LoginItem {
    enum State: Equatable {
        case on
        case off
        /// Registered, but switched off in System Settings → General →
        /// Login Items & Extensions until the user allows it there.
        case needsApproval
    }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }

    /// Returns the error message when the system refuses.
    @discardableResult
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
