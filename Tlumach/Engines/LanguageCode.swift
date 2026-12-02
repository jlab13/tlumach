import Foundation

/// Helpers for the language codes engines send and receive. Codes are
/// Google's; legacy aliases are folded the way the endpoints fold them.
enum LanguageCode {
    /// "auto" for detection, the canonical code, or nil for something that
    /// is not a language code at all.
    static func normalize(_ code: String?) -> String? {
        switch code ?? "" {
        case "", "auto", "detect": return "auto"
        case "zh", "zh-CN", "zh-cn", "zh-Hans": return "zh-CN"
        case "zh-TW", "zh-tw", "zh-Hant": return "zh-TW"
        case "he", "iw": return "he"
        case "no", "nb": return "no"
        case let other:
            return other.wholeMatch(of: /[A-Za-z]{2,3}(-[A-Za-z]{2,4})?/) != nil ? other : nil
        }
    }

    /// Whether two codes name one language: "uk" and "uk-UA" do (MyMemory
    /// answers with a region), "zh-CN" and "zh-TW" do not.
    static func same(_ a: String?, _ b: String?) -> Bool {
        guard let x = normalize(a), let y = normalize(b), x != "auto", y != "auto" else { return false }
        if x == y { return true }
        if x.hasPrefix("zh") || y.hasPrefix("zh") { return false }
        return x.split(separator: "-")[0].lowercased() == y.split(separator: "-")[0].lowercased()
    }

    /// A detected code as a table code ("uk-UA" → "uk"), or nil when the
    /// table has no such language.
    static func tableCode(_ code: String?) -> String? {
        guard let code = normalize(code), code != "auto" else { return nil }
        if Language.exists(code) { return code }
        let bare = String(code.split(separator: "-")[0]).lowercased()
        return Language.exists(bare) ? bare : nil
    }
}
