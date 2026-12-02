import Foundation

/// What one engine made of one chunk.
struct ChunkTranslation: Sendable, Equatable {
    var text: String
    /// The source language the engine detected, as it spelled it.
    var detected: String?
}

/// Why an engine gave up, in the words the status line shows.
struct EngineFailure: Error, Equatable {
    var reason: String
    static let badAnswer = EngineFailure(reason: "bad answer")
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

extension EngineFailure {
    /// The generic reason for a reply that is not a 2xx.
    static func http(_ status: Int) -> EngineFailure {
        EngineFailure(reason: "error \(status)")
    }
}

/// Parses untrusted JSON without throwing.
func parseJSON(_ data: Data) -> Any? {
    try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
}
