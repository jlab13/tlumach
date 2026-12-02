import Foundation

struct TranslationRequest: Sendable, Equatable {
    var text: String
    /// Table code or "auto".
    var from: String
    /// Table code, never "auto".
    var to: String
    /// The engine to try first; the others still back it up.
    var engine: EngineID
    /// Where text already in the target language goes instead ("auto"
    /// source only), e.g. `Language.alternate(for: to)`; nil leaves it be.
    var retarget: String?
}

struct SkippedEngine: Sendable, Equatable {
    var engine: EngineID
    var reason: EngineFailure
}

struct TranslationResult: Sendable, Equatable {
    var text: String
    /// nil when no request was needed (empty text, same language).
    var engine: EngineID?
    /// The source language as a table code, when known.
    var detected: String?
    /// Set when the text was in the target language already and went to
    /// this language instead.
    var retargeted: String?
    /// Engines tried first that did not answer, so a fallback is never silent.
    var skipped: [SkippedEngine] = []
}

enum TranslationError: Error, Equatable {
    case unsupportedLanguage(String)
    case noEngine(skipped: [SkippedEngine])

    var message: String {
        switch self {
        case .unsupportedLanguage(let code):
            String(localized: "unsupported language code: \(code)")
        case .noEngine:
            String(localized: "no engine answered — check the network or the daily rate limit")
        }
    }
}

/// Runs a translation through the engines in order, chunk by chunk, with a
/// second pass for text that turns out to be in the target language already.
/// Cancelling the calling task aborts the request in flight and throws
/// `CancellationError`.
struct Translator: Sendable {
    private let transport: any HTTPTransport
    private let engines: [EngineID: any TranslationEngine]
    private let directEngines: [EngineID: any DirectTranslationEngine]

    init(
        transport: any HTTPTransport = URLSessionTransport(),
        engines: [any TranslationEngine] = [GoogleEngine(), MyMemoryEngine()],
        directEngines: [any DirectTranslationEngine] = [AppleEngine()]
    ) {
        self.transport = transport
        self.engines = Dictionary(uniqueKeysWithValues: engines.map { ($0.id, $0) })
        self.directEngines = Dictionary(uniqueKeysWithValues: directEngines.map { ($0.id, $0) })
    }

    /// The preference is not a whitelist: the other engines still back it
    /// up. DeepL needs a key and spends a quota, so it runs only when chosen.
    func order(preferring preference: EngineID) -> [EngineID] {
        let order: [EngineID] = switch preference {
        case .deepl: [.deepl, .google, .mymemory]
        case .mymemory: [.mymemory, .google]
        case .google: [.google, .mymemory]
        // Chosen because the text must stay on this Mac: no online fallback.
        case .apple: [.apple]
        }
        return order.filter { engines[$0] != nil || directEngines[$0] != nil }
    }

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        let first = try await pass(request)

        guard request.from == Language.autoCode,
              let retarget = request.retarget, retarget != request.to,
              first.engine != nil,
              isAlreadyInTarget(first, request: request)
        else { return first }

        var again = request
        again.from = request.to
        again.to = retarget
        do {
            var second = try await pass(again)
            second.detected = request.to
            second.retargeted = retarget
            second.skipped = first.skipped + second.skipped
            return second
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // If the second pass fails, the first answer stands.
            return first
        }
    }

    /// Whether the first answer says the text was in the target language. An
    /// answer identical to the input with no detected language counts too:
    /// Google answers short input without naming its language.
    private func isAlreadyInTarget(_ result: TranslationResult, request: TranslationRequest) -> Bool {
        if LanguageCode.same(result.detected, request.to) { return true }
        return result.detected == nil
            && result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                == request.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One translation, no retargeting.
    private func pass(_ request: TranslationRequest) async throws -> TranslationResult {
        guard let from = LanguageCode.normalize(request.from) else {
            throw TranslationError.unsupportedLanguage(request.from)
        }
        guard let to = LanguageCode.normalize(request.to), to != "auto" else {
            throw TranslationError.unsupportedLanguage(request.to)
        }
        let sourceCode = from == "auto" ? nil : from
        if request.text.isEmpty || from == to {
            return TranslationResult(text: request.text, engine: nil, detected: sourceCode)
        }

        var skipped: [SkippedEngine] = []
        for id in order(preferring: request.engine) {
            do {
                var result: TranslationResult
                if let direct = directEngines[id] {
                    let piece = try await direct.translate(request.text, from: from, to: to)
                    result = TranslationResult(text: piece.text, engine: id, detected: piece.detected)
                } else if let engine = engines[id] {
                    result = try await run(engine, text: request.text, from: from, to: to)
                } else {
                    continue
                }
                result.detected = LanguageCode.tableCode(result.detected) ?? sourceCode
                result.skipped = skipped
                return result
            } catch let failure as EngineFailure {
                skipped.append(SkippedEngine(engine: id, reason: failure))
            }
        }
        throw TranslationError.noEngine(skipped: skipped)
    }

    /// Sends the chunks one at a time: a later one would only queue behind
    /// an endpoint that is already refusing us.
    private func run(
        _ engine: any TranslationEngine, text: String, from: String, to: String
    ) async throws -> TranslationResult {
        var pieces: [String] = []
        var detected: String?
        for chunk in TextChunker.chunks(text, width: engine.chunkSize) {
            try Task.checkCancellation()
            if chunk.isEmpty {
                pieces.append("")
                continue
            }
            let reply: HTTPReply
            do {
                reply = try await transport.send(engine.request(for: chunk, from: from, to: to))
            } catch let error as TransportError {
                throw error == .timeout ? EngineFailure.timeout : EngineFailure.unreachable
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw EngineFailure.unreachable
            }
            try Task.checkCancellation()
            let piece = try engine.parse(reply)
            pieces.append(piece.text)
            if detected == nil { detected = piece.detected }
        }
        return TranslationResult(text: pieces.joined(separator: "\n"), engine: engine.id, detected: detected)
    }
}
