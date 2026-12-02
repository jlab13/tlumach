import Foundation

/// `api.mymemory.translated.net/get` — keyless, about 5k characters a day
/// for anonymous use. The fallback when Google doesn't answer.
struct MyMemoryEngine: TranslationEngine {
    let id = EngineID.mymemory
    let chunkSize = 110 // one request is capped at 500 bytes; 110 fits in any script
    let timeout = Duration.seconds(15)

    func request(for chunk: String, from: String, to: String) -> HTTPRequest {
        var components = URLComponents(string: "https://api.mymemory.translated.net/get")!
        components.queryItems = [
            URLQueryItem(name: "q", value: chunk),
            URLQueryItem(name: "langpair", value: (from == "auto" ? "autodetect" : from) + "|" + to),
        ]
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return HTTPRequest(url: components.url!, timeout: timeout)
    }

    func parse(_ reply: HTTPReply) throws(EngineFailure) -> ChunkTranslation {
        guard reply.isOK else { throw .http(reply.status) }
        guard let parsed = parseJSON(reply.body) as? [String: Any] else { throw .badAnswer }

        // responseStatus comes as a number or as a string, depending on the path.
        let status = (parsed["responseStatus"] as? Int)
            ?? (parsed["responseStatus"] as? String).flatMap(Int.init)
        guard status == 200 else {
            throw EngineFailure(reason: status == 429 ? "daily limit reached" : "refused")
        }

        let data = parsed["responseData"] as? [String: Any] ?? [:]
        guard let text = data["translatedText"] as? String, !text.isEmpty else { throw .badAnswer }
        // MyMemory reports a spent quota inside the translated text itself.
        if text.contains("MYMEMORY WARNING") || text.contains("YOU USED ALL AVAILABLE FREE TRANSLATIONS") {
            throw EngineFailure(reason: "daily limit reached")
        }

        let detected = (data["detectedLanguage"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return ChunkTranslation(text: text, detected: detected)
    }
}
