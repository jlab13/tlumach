import Foundation
import Testing
@testable import Tlumach

/// A stand-in on-device engine with a scripted answer.
private struct FakeDirect: DirectTranslationEngine {
    let id = EngineID.apple
    let answer: @Sendable (String, String, String) throws -> ChunkTranslation
    func translate(_ text: String, from: String, to: String) async throws -> ChunkTranslation {
        try answer(text, from, to)
    }
}

private struct NoNetwork: HTTPTransport {
    func send(_ request: HTTPRequest) async throws -> HTTPReply {
        Issue.record("the on-device engine must not fall back to the network: \(request.url)")
        throw TransportError.unreachable
    }
}

@Suite("Apple engine")
struct AppleEngineTests {
    @Test func appleNeverFallsBackOnline() {
        let translator = Translator(transport: NoNetwork(), directEngines: [FakeDirect { _, _, _ in .init(text: "") }])
        #expect(translator.order(preferring: .apple) == [.apple])
    }

    @Test func failureStaysOnDevice() async {
        let translator = Translator(
            transport: NoNetwork(),
            directEngines: [FakeDirect { _, _, _ in throw EngineFailure.notDownloaded }]
        )
        await #expect(throws: TranslationError.noEngine(skipped: [SkippedEngine(engine: .apple, reason: .notDownloaded)])) {
            try await translator.translate(TranslationRequest(text: "hello", from: "en", to: "uk", engine: .apple))
        }
    }

    @Test func translatesAndRetargetsLikeTheOthers() async throws {
        let translator = Translator(transport: NoNetwork(), directEngines: [FakeDirect { text, from, to in
            // Ukrainian text with a Ukrainian target comes back unchanged first.
            if to == "uk" { return ChunkTranslation(text: text, detected: "uk") }
            return ChunkTranslation(text: "hello", detected: from)
        }])
        let result = try await translator.translate(
            TranslationRequest(text: "привіт", from: "auto", to: "uk", engine: .apple, retarget: "en")
        )
        #expect(result.engine == .apple)
        #expect(result.text == "hello")
        #expect(result.retargeted == "en")
    }

    @Test func detectsTheLanguageOnDevice() {
        #expect(AppleEngine.detect("Доброго ранку, як справи? Сьогодні гарна погода.") == "uk")
        #expect(AppleEngine.detect("Good morning, how are you today?") == "en")
    }

    @Test func mapsTableCodesToFrameworkLanguages() {
        #expect(AppleEngine.localeLanguage("zh-TW").maximalIdentifier.hasPrefix("zh-Hant"))
        #expect(AppleEngine.localeLanguage("no").languageCode?.identifier == "nb")
    }
}
