import Foundation
import Synchronization
import Testing
@testable import Tlumach

// MARK: - Helpers

private func reply(_ body: String, status: Int = 200) -> HTTPReply {
    HTTPReply(status: status, body: Data(body.utf8))
}

private func query(_ request: HTTPRequest) -> [String: String] {
    let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
}

/// A scripted transport: answers each request with the handler's reply and
/// records what was sent.
private final class StubTransport: HTTPTransport {
    typealias Handler = @Sendable (HTTPRequest) async throws -> HTTPReply
    private let handler: Handler
    private let log = Mutex<[HTTPRequest]>([])

    init(_ handler: @escaping Handler) { self.handler = handler }

    var requests: [HTTPRequest] { log.withLock { $0 } }
    var hosts: [String] { requests.compactMap { $0.url.host } }

    func send(_ request: HTTPRequest) async throws -> HTTPReply {
        log.withLock { $0.append(request) }
        return try await handler(request)
    }
}

private let googleHost = "clients5.google.com"
private let myMemoryHost = "api.mymemory.translated.net"

// MARK: - Language codes

@Suite("Language codes")
struct LanguageCodeTests {
    @Test func normalizesAliases() {
        #expect(LanguageCode.normalize("") == "auto")
        #expect(LanguageCode.normalize("detect") == "auto")
        #expect(LanguageCode.normalize("zh") == "zh-CN")
        #expect(LanguageCode.normalize("zh-Hant") == "zh-TW")
        #expect(LanguageCode.normalize("iw") == "he")
        #expect(LanguageCode.normalize("nb") == "no")
        #expect(LanguageCode.normalize("uk-UA") == "uk-UA") // regions are kept
        #expect(LanguageCode.normalize("en; rm -rf") == nil)
    }

    @Test func sameLanguage() {
        #expect(LanguageCode.same("uk", "uk-UA"))
        #expect(LanguageCode.same("iw", "he"))
        #expect(!LanguageCode.same("zh-CN", "zh-TW"))
        #expect(!LanguageCode.same("auto", "auto"))
        #expect(!LanguageCode.same(nil, "en"))
    }

    @Test func tableCode() {
        #expect(LanguageCode.tableCode("uk-UA") == "uk")
        #expect(LanguageCode.tableCode("zh") == "zh-CN")
        #expect(LanguageCode.tableCode("auto") == nil)
        #expect(LanguageCode.tableCode("haw") == nil)
    }
}

// MARK: - Chunking

@Suite("Text chunker")
struct TextChunkerTests {
    @Test func shortTextIsOneChunk() {
        #expect(TextChunker.chunks("hello\nworld", width: 20) == ["hello\nworld"])
        #expect(TextChunker.chunks("", width: 20) == [])
    }

    @Test func packsLinesWhileTheyFit() {
        #expect(TextChunker.chunks("aaa\nbbb\nccc", width: 7) == ["aaa\nbbb", "ccc"])
    }

    @Test func foldsAfterTheLastBlank() {
        #expect(TextChunker.chunks("one two three", width: 8) == ["one two ", "three"])
    }

    @Test func foldsMidWordWhenThereIsNoBlank() {
        #expect(TextChunker.chunks("abcdefghij", width: 4) == ["abcd", "efgh", "ij"])
    }

    @Test func keepsBlankLines() {
        let text = "\n\npara one\n\npara two"
        #expect(TextChunker.chunks(text, width: 100).joined(separator: "\n") == text)
    }

    @Test func neverSplitsASurrogatePair() {
        // Each emoji is two UTF-16 code units; width 3 would cut the second.
        let chunks = TextChunker.chunks("😀😀😀", width: 3)
        #expect(chunks == ["😀", "😀", "😀"])
    }

    @Test func everyChunkFits() {
        let text = String(repeating: "Lorem ipsum dolor sit amet, consectetur. ", count: 50)
        for chunk in TextChunker.chunks(text, width: 110) {
            #expect(chunk.utf16.count <= 110)
        }
    }
}

// MARK: - Parsers

@Suite("Google engine")
struct GoogleEngineTests {
    let engine = GoogleEngine()

    @Test func buildsTheRequest() {
        let request = engine.request(for: "a+b & c", from: "auto", to: "uk")
        #expect(request.url.host == googleHost)
        #expect(query(request) == ["client": "dict-chrome-ex", "sl": "auto", "tl": "uk", "q": "a+b & c"])
        #expect(request.url.absoluteString.contains("%2B"))
    }

    @Test func parsesSentences() throws {
        let result = try engine.parse(reply(#"[["Доброго ранку. ","en"],["Як справи?","en"]]"#))
        #expect(result == ChunkTranslation(text: "Доброго ранку. Як справи?", detected: "en"))
    }

    @Test func parsesShortAnswer() throws {
        #expect(try engine.parse(reply(#"["привіт"]"#)) == ChunkTranslation(text: "привіт", detected: nil))
    }

    @Test func dropsNonStrings() throws {
        let result = try engine.parse(reply(#"[["a","en"],[{"x":1}],"b"]"#))
        #expect(result.text == "ab")
    }

    @Test(arguments: [
        reply("<html>blocked</html>"),
        reply("[]"),
        reply("[42]"),
        reply("[\"x\"]", status: 429),
    ])
    func rejectsBadAnswers(answer: HTTPReply) {
        #expect(throws: EngineFailure.self) { try engine.parse(answer) }
    }
}

@Suite("MyMemory engine")
struct MyMemoryEngineTests {
    let engine = MyMemoryEngine()

    @Test func buildsTheRequest() {
        #expect(query(engine.request(for: "hi", from: "auto", to: "uk"))["langpair"] == "autodetect|uk")
        #expect(query(engine.request(for: "hi", from: "en", to: "uk"))["langpair"] == "en|uk")
    }

    @Test func parsesTheAnswer() throws {
        let body = #"{"responseData":{"translatedText":"Вітаємо!","detectedLanguage":"en"},"responseStatus":200}"#
        #expect(try engine.parse(reply(body)) == ChunkTranslation(text: "Вітаємо!", detected: "en"))
    }

    @Test func acceptsStatusAsString() throws {
        let body = #"{"responseData":{"translatedText":"x"},"responseStatus":"200"}"#
        #expect(try engine.parse(reply(body)).text == "x")
    }

    @Test func spentQuotaIsAFailure() {
        let body = #"{"responseData":{"translatedText":"MYMEMORY WARNING: YOU USED ALL AVAILABLE FREE TRANSLATIONS"},"responseStatus":200}"#
        #expect(throws: EngineFailure(reason: "daily limit reached")) { try engine.parse(reply(body)) }
    }

    @Test func refusedStatusIsAFailure() {
        let body = #"{"responseData":{"translatedText":"x"},"responseStatus":403}"#
        #expect(throws: EngineFailure.self) { try engine.parse(reply(body)) }
    }
}

// MARK: - Translator

@Suite("Translator")
struct TranslatorTests {
    private func request(
        _ text: String, from: String = "auto", to: String = "uk",
        engine: EngineID = .google, retarget: String? = "en"
    ) -> TranslationRequest {
        TranslationRequest(text: text, from: from, to: to, engine: engine, retarget: retarget)
    }

    @Test func translatesWithGoogle() async throws {
        let transport = StubTransport { _ in reply(#"[["привіт","en"]]"#) }
        let result = try await Translator(transport: transport).translate(request("hello"))
        #expect(result == TranslationResult(text: "привіт", engine: .google, detected: "en"))
        #expect(transport.hosts == [googleHost])
    }

    @Test func fallsBackToMyMemoryAndSaysWhy() async throws {
        let transport = StubTransport { request in
            if request.url.host == googleHost { throw TransportError.timeout }
            return reply(#"{"responseData":{"translatedText":"привіт","detectedLanguage":"en-GB"},"responseStatus":200}"#)
        }
        let result = try await Translator(transport: transport).translate(request("hello"))
        #expect(result.engine == .mymemory)
        #expect(result.detected == "en")
        #expect(result.skipped == [SkippedEngine(engine: .google, reason: "timeout")])
    }

    @Test func preferenceOnlyReorders() {
        let translator = Translator(transport: StubTransport { _ in reply("") })
        #expect(translator.order(preferring: .google) == [.google, .mymemory])
        #expect(translator.order(preferring: .mymemory) == [.mymemory, .google])
        // No DeepL engine registered yet: it is left out, the rest back it up.
        #expect(translator.order(preferring: .deepl) == [.google, .mymemory])
    }

    @Test func noEngineAnsweredListsEveryReason() async {
        let transport = StubTransport { request in
            request.url.host == googleHost ? reply("<html>", status: 503) : reply("{}", status: 200)
        }
        await #expect(throws: TranslationError.noEngine(skipped: [
            SkippedEngine(engine: .google, reason: "error 503"),
            SkippedEngine(engine: .mymemory, reason: "refused"),
        ])) {
            try await Translator(transport: transport).translate(request("hello"))
        }
    }

    @Test func textInTheTargetLanguageIsRetargeted() async throws {
        let transport = StubTransport { request in
            query(request)["tl"] == "uk"
                ? reply(#"[["привіт","uk"]]"#)
                : reply(#"[["hello","uk"]]"#)
        }
        let result = try await Translator(transport: transport).translate(request("привіт"))
        #expect(result.text == "hello")
        #expect(result.detected == "uk")
        #expect(result.retargeted == "en")
        #expect(transport.requests.map { query($0)["sl"] } == ["auto", "uk"])
    }

    @Test func identicalAnswerWithoutDetectionCountsAsAlreadyThere() async throws {
        let transport = StubTransport { request in
            query(request)["tl"] == "uk" ? reply(#"["привіт"]"#) : reply(#"["hi"]"#)
        }
        let result = try await Translator(transport: transport).translate(request(" привіт "))
        #expect(result.text == "hi")
        #expect(result.retargeted == "en")
    }

    @Test func failedSecondPassKeepsTheFirstAnswer() async throws {
        let transport = StubTransport { request in
            if query(request)["tl"] == "uk" { return reply(#"[["привіт","uk"]]"#) }
            throw TransportError.unreachable
        }
        let result = try await Translator(transport: transport).translate(request("привіт"))
        #expect(result.text == "привіт")
        #expect(result.retargeted == nil)
    }

    @Test func noRetargetForAConcreteSource() async throws {
        let transport = StubTransport { _ in reply(#"[["привіт","uk"]]"#) }
        let result = try await Translator(transport: transport)
            .translate(request("привіт", from: "en"))
        #expect(result.retargeted == nil)
        #expect(transport.requests.count == 1)
    }

    @Test func sameLanguageOrEmptyTextNeedsNoRequest() async throws {
        let transport = StubTransport { _ in Issue.record("no request expected"); return reply("") }
        let translator = Translator(transport: transport)
        #expect(try await translator.translate(request("x", from: "uk")).text == "x")
        #expect(try await translator.translate(request("")).text == "")
    }

    @Test func rejectsBadLanguageCodes() async {
        let translator = Translator(transport: StubTransport { _ in reply("") })
        await #expect(throws: TranslationError.unsupportedLanguage("auto")) {
            try await translator.translate(request("x", to: "auto"))
        }
        await #expect(throws: TranslationError.unsupportedLanguage("en&x=1")) {
            try await translator.translate(request("x", from: "en&x=1"))
        }
    }

    @Test func longTextIsChunkedAndRejoined() async throws {
        let transport = StubTransport { request in
            let q = query(request)["q"] ?? ""
            return reply(#"[[""# + q.uppercased() + #"","en"]]"#)
        }
        let line = String(repeating: "word ", count: 100) // 500 code units
        let text = line + "\n" + line
        let result = try await Translator(transport: transport).translate(request(text, from: "en"))
        #expect(transport.requests.count == 2) // Google takes 700 per chunk
        #expect(result.text == text.uppercased())
    }

    @Test func cancellationStopsTheRequest() async {
        let transport = StubTransport { _ in
            try await Task.sleep(for: .seconds(30))
            return reply(#"["late"]"#)
        }
        let task = Task { try await Translator(transport: transport).translate(request("hello")) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        let outcome = await task.result
        #expect(throws: CancellationError.self) { try outcome.get() }
        #expect(transport.requests.count == 1) // no fallback after a cancel
    }
}
