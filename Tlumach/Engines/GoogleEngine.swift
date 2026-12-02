import Foundation

/// `clients5.google.com/translate_a/t?client=dict-chrome-ex` — the keyless
/// endpoint the Chrome dictionary extension talks to. Fast, good quality,
/// unofficial: it may change or vanish without notice.
struct GoogleEngine: TranslationEngine {
    let id = EngineID.google
    let chunkSize = 700 // keeps even 4-byte glyphs inside URL limits
    let timeout = Duration.seconds(12)

    func request(for chunk: String, from: String, to: String) -> HTTPRequest {
        var components = URLComponents(string: "https://clients5.google.com/translate_a/t")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: from),
            URLQueryItem(name: "tl", value: to),
            URLQueryItem(name: "q", value: chunk),
        ]
        // URLComponents leaves "+" alone, which a server reads as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return HTTPRequest(url: components.url!, timeout: timeout)
    }

    func parse(_ reply: HTTPReply) throws(EngineFailure) -> ChunkTranslation {
        guard reply.isOK else { throw .http(reply.status) }
        // A blocked or malformed answer is an HTML page.
        guard reply.body.first == UInt8(ascii: "["),
              let parsed = parseJSON(reply.body) as? [Any], !parsed.isEmpty
        else { throw .badAnswer }

        if let first = parsed[0] as? [Any] {
            // [["translated", "detected", …], …] — one entry per sentence.
            // Anything that is not a string is dropped, not stringified: the
            // answer is untrusted network data.
            var text = ""
            for entry in parsed {
                if let entry = entry as? [Any], let piece = entry.first as? String {
                    text += piece
                } else if let piece = entry as? String {
                    text += piece
                }
            }
            let detected = first.count > 1 ? first[1] as? String : nil
            return ChunkTranslation(text: text, detected: detected)
        }

        // ["translated"] — the shape the endpoint answers short input with.
        guard let text = parsed[0] as? String else { throw .badAnswer }
        return ChunkTranslation(text: text, detected: nil)
    }
}
