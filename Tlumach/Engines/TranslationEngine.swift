import Foundation

/// What one engine made of one chunk.
struct ChunkTranslation: Sendable, Equatable {
    var text: String
    /// The source language the engine detected, as it spelled it.
    var detected: String?
}

/// Why an engine gave up.
enum EngineFailure: Error, Equatable, Sendable {
    case timeout
    case unreachable
    case badAnswer
    case http(Int)
    case dailyLimit
    case refused

    /// The words the status line shows.
    var message: String {
        switch self {
        case .timeout: String(localized: "timeout", comment: "Engine failure reason")
        case .unreachable: String(localized: "unreachable", comment: "Engine failure reason")
        case .badAnswer: String(localized: "bad answer", comment: "Engine failure reason")
        case .http(let status): String(localized: "error \(status)", comment: "Engine failure reason: HTTP status")
        case .dailyLimit: String(localized: "daily limit reached", comment: "Engine failure reason")
        case .refused: String(localized: "refused", comment: "Engine failure reason")
        }
    }
}

/// One translation backend: how to ask it, and how to read its answer.
/// The `Translator` does the chunking, sending and falling back.
protocol TranslationEngine: Sendable {
    var id: EngineID { get }
    /// Largest chunk, in UTF-16 code units, one request may carry.
    var chunkSize: Int { get }
    var timeout: Duration { get }

    /// `from` is a normalized code or "auto"; `to` is never "auto".
    func request(for chunk: String, from: String, to: String) -> HTTPRequest
    func parse(_ reply: HTTPReply) throws(EngineFailure) -> ChunkTranslation
}

/// Parses untrusted JSON without throwing.
func parseJSON(_ data: Data) -> Any? {
    try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
}
