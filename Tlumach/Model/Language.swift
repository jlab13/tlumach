import Foundation

/// One entry of the language table. Codes are the ones Google's endpoints
/// speak ("auto", "zh-CN", "pt"); engines map them to their own dialects.
/// The English name comes first for searching, the native name keeps the
/// picker usable for readers who don't read English.
struct Language: Hashable, Sendable, Identifiable {
    let code: String
    let name: String
    let native: String

    var id: String { code }

    /// "EN", "ZH-CN" — what fits on a chip.
    var chip: String {
        code == Self.autoCode ? String(localized: "AUTO", comment: "Chip for automatic language detection") : code.uppercased()
    }

    /// "English (English)" feels silly; the native name is the interesting one.
    var subtitle: String { native == name ? code : native }

    /// The name in the app's UI language: the table's English name in the
    /// English UI, the system's name for the language otherwise ("Німецька").
    var displayName: String {
        Self.displayName(for: self, uiLanguage: Self.uiLanguage)
    }

    /// The language the app's UI is shown in ("en", "uk").
    static var uiLanguage: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    static func displayName(for language: Language, uiLanguage: String) -> String {
        if language.code == autoCode {
            return String(localized: "Detect language", comment: "Language picker entry for automatic detection")
        }
        guard uiLanguage != "en" else { return language.name }
        // Identifiers the system names better than the table codes do.
        let identifier = switch language.code {
        case "zh-CN": "zh-Hans"
        case "zh-TW": "zh-Hant"
        case "tl": "fil"
        default: language.code
        }
        let locale = Locale(identifier: uiLanguage)
        guard let name = locale.localizedString(forIdentifier: identifier), !name.isEmpty else {
            return language.name
        }
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    static let autoCode = "auto"
}

extension Language {
    static let all: [Language] = [
        Language(code: "auto", name: "Detect language", native: "Auto"),
        Language(code: "en", name: "English", native: "English"),
        Language(code: "ky", name: "Kyrgyz", native: "Кыргызча"),
        Language(code: "kk", name: "Kazakh", native: "Қазақша"),
        Language(code: "uz", name: "Uzbek", native: "Oʻzbekcha"),
        Language(code: "tg", name: "Tajik", native: "Тоҷикӣ"),
        Language(code: "tk", name: "Turkmen", native: "Türkmençe"),
        Language(code: "az", name: "Azerbaijani", native: "Azərbaycan"),
        Language(code: "tr", name: "Turkish", native: "Türkçe"),
        Language(code: "uk", name: "Ukrainian", native: "Українська"),
        Language(code: "be", name: "Belarusian", native: "Беларуская"),
        Language(code: "hy", name: "Armenian", native: "Հայերեն"),
        Language(code: "ka", name: "Georgian", native: "ქართული"),
        Language(code: "he", name: "Hebrew", native: "עברית"),
        Language(code: "ar", name: "Arabic", native: "العربية"),
        Language(code: "fa", name: "Persian", native: "فارسی"),
        Language(code: "ur", name: "Urdu", native: "اردو"),
        Language(code: "hi", name: "Hindi", native: "हिन्दी"),
        Language(code: "bn", name: "Bengali", native: "বাংলা"),
        Language(code: "ta", name: "Tamil", native: "தமிழ்"),
        Language(code: "te", name: "Telugu", native: "తెలుగు"),
        Language(code: "ne", name: "Nepali", native: "नेपाली"),
        Language(code: "si", name: "Sinhala", native: "සිංහල"),
        Language(code: "mn", name: "Mongolian", native: "Монгол"),
        Language(code: "zh-CN", name: "Chinese (simplified)", native: "简体中文"),
        Language(code: "zh-TW", name: "Chinese (traditional)", native: "繁體中文"),
        Language(code: "ja", name: "Japanese", native: "日本語"),
        Language(code: "ko", name: "Korean", native: "한국어"),
        Language(code: "th", name: "Thai", native: "ไทย"),
        Language(code: "vi", name: "Vietnamese", native: "Tiếng Việt"),
        Language(code: "id", name: "Indonesian", native: "Bahasa Indonesia"),
        Language(code: "ms", name: "Malay", native: "Bahasa Melayu"),
        Language(code: "tl", name: "Filipino", native: "Filipino"),
        Language(code: "de", name: "German", native: "Deutsch"),
        Language(code: "fr", name: "French", native: "Français"),
        Language(code: "es", name: "Spanish", native: "Español"),
        Language(code: "it", name: "Italian", native: "Italiano"),
        Language(code: "pt", name: "Portuguese", native: "Português"),
        Language(code: "nl", name: "Dutch", native: "Nederlands"),
        Language(code: "sv", name: "Swedish", native: "Svenska"),
        Language(code: "no", name: "Norwegian", native: "Norsk"),
        Language(code: "da", name: "Danish", native: "Dansk"),
        Language(code: "fi", name: "Finnish", native: "Suomi"),
        Language(code: "is", name: "Icelandic", native: "Íslenska"),
        Language(code: "pl", name: "Polish", native: "Polski"),
        Language(code: "cs", name: "Czech", native: "Čeština"),
        Language(code: "sk", name: "Slovak", native: "Slovenčina"),
        Language(code: "hu", name: "Hungarian", native: "Magyar"),
        Language(code: "ro", name: "Romanian", native: "Română"),
        Language(code: "bg", name: "Bulgarian", native: "Български"),
        Language(code: "el", name: "Greek", native: "Ελληνικά"),
        Language(code: "sr", name: "Serbian", native: "Српски"),
        Language(code: "hr", name: "Croatian", native: "Hrvatski"),
        Language(code: "sl", name: "Slovenian", native: "Slovenščina"),
        Language(code: "bs", name: "Bosnian", native: "Bosanski"),
        Language(code: "mk", name: "Macedonian", native: "Македонски"),
        Language(code: "sq", name: "Albanian", native: "Shqip"),
        Language(code: "lt", name: "Lithuanian", native: "Lietuvių"),
        Language(code: "lv", name: "Latvian", native: "Latviešu"),
        Language(code: "et", name: "Estonian", native: "Eesti"),
        Language(code: "sw", name: "Swahili", native: "Kiswahili"),
        Language(code: "eo", name: "Esperanto", native: "Esperanto"),
    ]

    private static let index: [String: Language] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.code, $0) })

    static func byCode(_ code: String) -> Language? { index[code] }

    static func exists(_ code: String) -> Bool { index[code] != nil }

    /// The fallback pair partner: English, or — when English is taken — the
    /// user's own language, Ukrainian if that is English too.
    static func alternate(for code: String, preferred: String = Language.preferred()) -> String {
        guard code == "en" else { return "en" }
        return preferred == "en" ? "uk" : preferred
    }

    /// Languages matching `query` by code prefix, English or native name.
    /// Code-prefix matches come first, so "e" lands on English before French.
    static func search(_ query: String) -> [Language] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return all }

        var byPrefix: [Language] = []
        var byName: [Language] = []
        for language in all {
            if language.code.lowercased().hasPrefix(q) {
                byPrefix.append(language)
            } else if language.name.lowercased().contains(q)
                        || language.native.lowercased().contains(q)
                        || language.displayName.lowercased().contains(q) {
                byName.append(language)
            }
        }
        return byPrefix + byName
    }

    // MARK: - Locale

    /// A locale identifier ("uk-UA", "en_US", "zh-Hant-TW", "nb") as a table
    /// code, or nil when it has no language part.
    static func code(forLocaleIdentifier identifier: String) -> String? {
        let base = identifier
            .split(separator: ".", maxSplits: 1).first
            .map { $0.split(separator: "@", maxSplits: 1).first ?? "" } ?? ""
        let parts = base.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let first = parts.first, !first.isEmpty, first != "C", first != "POSIX" else { return nil }

        let lang = first.lowercased()
        let rest = parts.dropFirst()
        switch lang {
        case "zh":
            let traditional = rest.contains { ["hant", "tw", "hk", "mo"].contains($0.lowercased()) }
            return traditional ? "zh-TW" : "zh-CN"
        case "nb", "nn": return "no"
        case "iw": return "he"
        case "fil": return "tl"
        default: return lang
        }
    }

    /// The user's own language for the default target: the first of
    /// `identifiers` (most preferred first) that the table knows, else English.
    static func preferred(from identifiers: [String] = Locale.preferredLanguages) -> String {
        for identifier in identifiers {
            if let code = code(forLocaleIdentifier: identifier), code != autoCode, exists(code) {
                return code
            }
        }
        return "en"
    }
}
