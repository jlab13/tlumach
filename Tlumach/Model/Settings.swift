import AppKit

enum EngineID: String, Codable, CaseIterable, Sendable {
    case google
    case deepl
    case apple
    case mymemory

    var title: String {
        switch self {
        case .google: "Google"
        case .deepl: "DeepL"
        case .apple: "Apple"
        case .mymemory: "MyMemory"
        }
    }
}

/// What survives a restart: the language pair (Auto included), the
/// translate-while-typing switch and the engine. Pane text is never saved.
struct Settings: Equatable, Sendable {
    var source: String
    var target: String
    var autoTranslate: Bool
    var engine: EngineID
    /// ⌘C+C in any app copies and opens the translation.
    var doubleCopy: Bool = true
    /// The global shortcut that opens and closes the panel.
    var hotkey: Hotkey = .defaultOpen

    static func defaults(target: String = Language.preferred()) -> Settings {
        Settings(source: Language.autoCode, target: target, autoTranslate: true, engine: .google)
    }
}

/// Persists `Settings` as one JSON blob in `UserDefaults`.
/// Loading is forgiving: every field is checked on its own, so one bad or
/// missing value falls back to its default instead of discarding the rest.
struct SettingsStore: Sendable {
    static let key = "settings"

    private let suiteName: String?

    /// - Parameter suiteName: a `UserDefaults` suite; nil means the app's own.
    init(suiteName: String? = nil) {
        self.suiteName = suiteName
    }

    private var defaults: UserDefaults {
        suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    func load(fallback: Settings = .defaults()) -> Settings {
        guard let data = defaults.data(forKey: Self.key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return fallback }

        var settings = fallback
        // Auto is a real source choice; only the target can never be auto.
        if let source = stored.source, Language.exists(source) {
            settings.source = source
        }
        if let target = stored.target, Language.exists(target), target != Language.autoCode {
            settings.target = target
        }
        if let auto = stored.auto {
            settings.autoTranslate = auto
        }
        if let engine = stored.engine.flatMap(EngineID.init(rawValue:)) {
            settings.engine = engine
        }
        if let doubleCopy = stored.doubleCopy {
            settings.doubleCopy = doubleCopy
        }
        if let key = stored.hotkeyKey, let modifiers = stored.hotkeyModifiers,
           let keyCode = UInt16(exactly: key) {
            let hotkey = Hotkey(keyCode: keyCode, modifiers: NSEvent.ModifierFlags(rawValue: modifiers))
            if hotkey.isValidGlobal { settings.hotkey = hotkey }
        }
        return settings
    }

    func save(_ settings: Settings) {
        let stored = Stored(
            version: 1,
            source: settings.source,
            target: settings.target,
            auto: settings.autoTranslate,
            engine: settings.engine.rawValue,
            doubleCopy: settings.doubleCopy,
            hotkeyKey: Int(settings.hotkey.keyCode),
            hotkeyModifiers: settings.hotkey.modifiers.rawValue
        )
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Self.key)
        }
    }

    /// On-disk shape, same keys as the Linux version's translate.json.
    private struct Stored: Codable {
        var version: Int?
        var source: String?
        var target: String?
        var auto: Bool?
        var engine: String?
        var doubleCopy: Bool?
        var hotkeyKey: Int?
        var hotkeyModifiers: UInt?
    }
}
