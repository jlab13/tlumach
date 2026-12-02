import Foundation
import NaturalLanguage
import Translation

/// An engine that translates in-process instead of over HTTP.
protocol DirectTranslationEngine: Sendable {
    var id: EngineID { get }
    /// `from` is a normalized code or "auto"; `to` is never "auto".
    func translate(_ text: String, from: String, to: String) async throws -> ChunkTranslation
}

/// Apple's on-device translation (the Translation framework). Nothing
/// leaves the Mac and no key is needed, but only languages downloaded in
/// System Settings → General → Language & Region → Translation Languages
/// work: without SwiftUI an app can't offer the download itself.
struct AppleEngine: DirectTranslationEngine {
    let id = EngineID.apple

    func translate(_ text: String, from: String, to: String) async throws -> ChunkTranslation {
        let sourceCode: String
        if from == Language.autoCode {
            guard let detected = Self.detect(text) else { throw EngineFailure.cannotDetect }
            sourceCode = detected
        } else {
            sourceCode = from
        }
        // Same language: nothing to do; the translator may retarget it.
        if LanguageCode.same(sourceCode, to) {
            return ChunkTranslation(text: text, detected: sourceCode)
        }

        let source = Self.localeLanguage(sourceCode)
        let target = Self.localeLanguage(to)
        switch await LanguageAvailability().status(from: source, to: target) {
        case .installed: break
        case .supported: throw EngineFailure.notDownloaded
        case .unsupported: throw EngineFailure.languageNotSupported
        @unknown default: throw EngineFailure.languageNotSupported
        }

        do {
            let session = TranslationSession(installedSource: source, target: target)
            let response = try await session.translate(text)
            return ChunkTranslation(text: response.targetText, detected: sourceCode)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Self.failure(for: error)
        }
    }

    /// The dominant language of `text` as a table code.
    static func detect(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage else { return nil }
        return LanguageCode.tableCode(language.rawValue)
    }

    /// Table code → the language identifier the framework expects.
    static func localeLanguage(_ code: String) -> Locale.Language {
        switch code {
        case "zh-CN": Locale.Language(identifier: "zh-Hans")
        case "zh-TW": Locale.Language(identifier: "zh-Hant")
        case "no": Locale.Language(identifier: "nb")
        case "tl": Locale.Language(identifier: "fil")
        default: Locale.Language(identifier: code)
        }
    }

    static func failure(for error: any Error) -> EngineFailure {
        switch error {
        case Translation.TranslationError.notInstalled: .notDownloaded
        case Translation.TranslationError.unsupportedSourceLanguage,
             Translation.TranslationError.unsupportedTargetLanguage,
             Translation.TranslationError.unsupportedLanguagePairing: .languageNotSupported
        case Translation.TranslationError.unableToIdentifyLanguage: .cannotDetect
        default: .unavailable
        }
    }
}
