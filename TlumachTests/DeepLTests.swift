import AppKit
import Foundation
import Synchronization
import Testing
@testable import Tlumach

private func reply(_ body: String, status: Int = 200) -> HTTPReply {
    HTTPReply(status: status, body: Data(body.utf8))
}

private final class Recorder: HTTPTransport {
    typealias Handler = @Sendable (HTTPRequest) async throws -> HTTPReply
    private let handler: Handler
    private let log = Mutex<[HTTPRequest]>([])
    init(_ handler: @escaping Handler) { self.handler = handler }
    var requests: [HTTPRequest] { log.withLock { $0 } }
    func send(_ request: HTTPRequest) async throws -> HTTPReply {
        log.withLock { $0.append(request) }
        return try await handler(request)
    }
}

@Suite("DeepL engine")
struct DeepLEngineTests {
    @Test func freeAndProKeysUseTheirOwnHosts() {
        #expect(DeepLAPI.baseURL(for: "abc:fx").host == "api-free.deepl.com")
        #expect(DeepLAPI.baseURL(for: "abc").host == "api.deepl.com")
    }

    @Test func translateIsAJSONPostWithTheKeyInAHeader() throws {
        let engine = DeepLEngine(key: "secret:fx", region: "GB")
        let request = engine.request(for: "hello", from: "auto", to: "en")
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api-free.deepl.com/v2/translate")
        #expect(!request.url.absoluteString.contains("secret"))
        #expect(request.headers["Authorization"] == "DeepL-Auth-Key secret:fx")
        #expect(request.headers["Content-Type"] == "application/json")
        let body = try #require(JSONSerialization.jsonObject(with: request.body ?? Data()) as? [String: Any])
        #expect(body["text"] as? [String] == ["hello"])
        #expect(body["target_lang"] as? String == "EN-GB")
        #expect(body["source_lang"] == nil) // auto: let DeepL detect
    }

    @Test func languageCodes() {
        #expect(DeepLEngine.sourceCode("zh-TW") == "ZH")
        #expect(DeepLEngine.sourceCode("no") == "NB")
        #expect(DeepLEngine.sourceCode("uk") == "UK")
        #expect(DeepLEngine.targetCode("en", region: "UA") == "EN-US")
        #expect(DeepLEngine.targetCode("pt", region: "PT") == "PT-PT")
        #expect(DeepLEngine.targetCode("pt", region: nil) == "PT-BR")
        #expect(DeepLEngine.targetCode("zh-TW", region: nil) == "ZH-HANT")
        #expect(DeepLEngine.tableCode("ZH") == "zh-CN")
        #expect(DeepLEngine.tableCode("EN") == "en")
    }

    @Test func parsesTheAnswer() throws {
        let engine = DeepLEngine(key: "k")
        let result = try engine.parse(reply(#"{"translations":[{"detected_source_language":"EN","text":"Привіт"}]}"#))
        #expect(result == ChunkTranslation(text: "Привіт", detected: "en"))
    }

    @Test(arguments: [
        (400, EngineFailure.languageNotSupported),
        (403, .keyRejected),
        (429, .tooManyRequests),
        (456, .quotaExceeded),
        (503, .unavailable),
        (418, .http(418)),
    ])
    func statusesHaveReasons(status: Int, failure: EngineFailure) {
        #expect(throws: failure) { try DeepLEngine(key: "k").parse(reply("{}", status: status)) }
    }

    @Test func usage() throws {
        let usage = try DeepLAPI.parseUsage(reply(#"{"character_count":12345,"character_limit":500000}"#))
        #expect(usage == DeepLUsage(used: 12345, limit: 500_000))
        #expect(usage.short == "12k / 500k")
        #expect(DeepLUsage.short(1_250_000) == "1.3M")
        #expect(DeepLUsage.short(2_000_000) == "2M")
        #expect(DeepLUsage.short(999) == "999")
        #expect(throws: EngineFailure.badAnswer) { try DeepLAPI.parseUsage(reply("{}")) }
        #expect(throws: EngineFailure.keyRejected) { try DeepLAPI.parseUsage(reply("", status: 403)) }
    }

    @Test func usageCheckIsAGetThatSpendsNoQuota() async throws {
        let transport = Recorder { _ in reply(#"{"character_count":0,"character_limit":500000}"#) }
        _ = try await DeepLAPI.usage(key: "abc", transport: transport)
        #expect(transport.requests.map(\.method) == ["GET"])
        #expect(transport.requests.first?.url.path == "/v2/usage")
    }
}

@Suite("Translator with DeepL")
struct TranslatorDeepLTests {
    private func translator(_ transport: Recorder) -> Translator {
        Translator(transport: transport, engines: [GoogleEngine(), MyMemoryEngine(), DeepLEngine(key: "k:fx")])
    }

    @Test func deepLGoesFirstWhenChosen() async throws {
        let transport = Recorder { request in
            #expect(request.url.host == "api-free.deepl.com")
            return reply(#"{"translations":[{"detected_source_language":"EN","text":"Привіт"}]}"#)
        }
        let result = try await translator(transport).translate(
            TranslationRequest(text: "Hello", from: "auto", to: "uk", engine: .deepl, retarget: nil)
        )
        #expect(result.engine == .deepl)
        #expect(result.text == "Привіт")
    }

    @Test func googleTakesOverWhenTheQuotaIsSpent() async throws {
        let transport = Recorder { request in
            request.url.host == "api-free.deepl.com" ? reply("", status: 456) : reply(#"[["Привіт","en"]]"#)
        }
        let result = try await translator(transport).translate(
            TranslationRequest(text: "Hello", from: "auto", to: "uk", engine: .deepl, retarget: nil)
        )
        #expect(result.engine == .google)
        #expect(result.skipped == [SkippedEngine(engine: .deepl, reason: .quotaExceeded)])
    }

    @Test func deepLIsNeverTriedUnlessChosen() {
        let t = translator(Recorder { _ in reply("") })
        #expect(t.order(preferring: .google) == [.google, .mymemory])
        #expect(t.order(preferring: .deepl) == [.deepl, .google, .mymemory])
    }
}

@Suite("Keychain store")
struct KeychainStoreTests {
    @Test func savesReplacesAndDeletes() {
        let store = KeychainStore(service: "com.jlab13.tlumach.tests", account: UUID().uuidString)
        defer { store.delete() }
        #expect(store.read() == nil)
        #expect(store.save("first"))
        #expect(store.read() == "first")
        #expect(store.save("second"))
        #expect(store.read() == "second")
        #expect(store.delete())
        #expect(store.read() == nil)
        #expect(store.delete()) // deleting nothing is fine
    }
}

@MainActor
@Suite("DeepL key shortcut")
struct DeepLKeyShortcutTests {
    @Test func commandShiftE() {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
            windowNumber: 0, context: nil, characters: "E",
            charactersIgnoringModifiers: "E", isARepeat: false, keyCode: 14
        )!
        #expect(PanelCommand(event: event) == .deepLKey)
    }
}
