import Foundation

/// The official DeepL API. Free-plan keys (ending in ":fx") go to
/// api-free.deepl.com, the others to api.deepl.com. The key travels in the
/// Authorization header of a POST, never in a URL.
struct DeepLEngine: TranslationEngine {
    let id = EngineID.deepl
    let chunkSize = 20_000 // a POST body; DeepL takes up to 128 KiB per request
    let timeout = Duration.seconds(15)

    let key: String
    /// The user's region ("GB", "PT"), to pick DeepL's English and
    /// Portuguese target variants; US and Brazilian otherwise.
    var region: String? = Locale.current.region?.identifier

    func request(for chunk: String, from: String, to: String) -> HTTPRequest {
        var body: [String: Any] = ["text": [chunk], "target_lang": Self.targetCode(to, region: region)]
        if let source = Self.sourceCode(from) { body["source_lang"] = source }
        var request = DeepLAPI.request(key: key, path: "/v2/translate", timeout: timeout)
        request.method = "POST"
        request.headers["Content-Type"] = "application/json"
        request.body = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }

    /// {"translations": [{"detected_source_language": "EN", "text": "…"}]}
    func parse(_ reply: HTTPReply) throws(EngineFailure) -> ChunkTranslation {
        guard reply.isOK else { throw DeepLAPI.failure(for: reply.status) }
        guard let parsed = parseJSON(reply.body) as? [String: Any],
              let translations = parsed["translations"] as? [[String: Any]],
              let text = translations.first?["text"] as? String
        else { throw .badAnswer }
        let detected = (translations.first?["detected_source_language"] as? String).flatMap(Self.tableCode)
        return ChunkTranslation(text: text, detected: detected)
    }

    // MARK: - Language codes

    /// Table code → DeepL source code: the bare language, no variant; nil for auto.
    static func sourceCode(_ code: String) -> String? {
        switch code {
        case "auto": nil
        case "zh-CN", "zh-TW": "ZH"
        case "no": "NB"
        default: code.uppercased()
        }
    }

    /// Table code → DeepL target code. English and Portuguese need a variant.
    static func targetCode(_ code: String, region: String?) -> String {
        let region = region?.uppercased() ?? ""
        switch code {
        case "en": return ["GB", "IE", "AU", "NZ", "IN", "ZA"].contains(region) ? "EN-GB" : "EN-US"
        case "pt": return region == "PT" ? "PT-PT" : "PT-BR"
        case "zh-CN": return "ZH-HANS"
        case "zh-TW": return "ZH-HANT"
        case "no": return "NB"
        default: return code.uppercased()
        }
    }

    /// DeepL's detected language → table code.
    static func tableCode(_ code: String) -> String? {
        switch code.uppercased() {
        case "": nil
        case "ZH": "zh-CN"
        case "NB": "no"
        default: code.lowercased()
        }
    }
}

/// This month's character count, from /v2/usage.
struct DeepLUsage: Equatable, Sendable {
    var used: Int
    var limit: Int

    /// "12k / 500k" — what fits on the engine chip.
    var short: String { "\(Self.short(used)) / \(Self.short(limit))" }

    static func short(_ n: Int) -> String {
        if n >= 1_000_000 {
            let millions = (Double(n) / 100_000).rounded() / 10
            return millions == millions.rounded() ? "\(Int(millions))M" : "\(millions)M"
        }
        if n >= 1000 { return "\(Int((Double(n) / 1000).rounded()))k" }
        return "\(max(0, n))"
    }
}

/// Requests and replies shared by translating and checking a key.
enum DeepLAPI {
    static func baseURL(for key: String) -> URL {
        URL(string: key.hasSuffix(":fx") ? "https://api-free.deepl.com" : "https://api.deepl.com")!
    }

    static func request(key: String, path: String, timeout: Duration = .seconds(10)) -> HTTPRequest {
        HTTPRequest(
            url: baseURL(for: key).appending(path: path),
            headers: ["Authorization": "DeepL-Auth-Key \(key)"],
            timeout: timeout
        )
    }

    /// Why DeepL said no.
    static func failure(for status: Int) -> EngineFailure {
        switch status {
        case 400: .languageNotSupported
        case 401, 403: .keyRejected
        case 429: .tooManyRequests
        case 456: .quotaExceeded
        case 500...: .unavailable
        default: .http(status)
        }
    }

    /// Reads the month's usage. Spends no quota, so it also checks a key.
    static func usage(key: String, transport: any HTTPTransport) async throws -> DeepLUsage {
        let reply: HTTPReply
        do {
            reply = try await transport.send(request(key: key, path: "/v2/usage"))
        } catch let error as TransportError {
            throw error == .timeout ? EngineFailure.timeout : EngineFailure.unreachable
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw EngineFailure.unreachable
        }
        return try parseUsage(reply)
    }

    static func parseUsage(_ reply: HTTPReply) throws(EngineFailure) -> DeepLUsage {
        guard reply.isOK else { throw failure(for: reply.status) }
        guard let parsed = parseJSON(reply.body) as? [String: Any],
              let used = parsed["character_count"] as? Int,
              let limit = parsed["character_limit"] as? Int
        else { throw .badAnswer }
        return DeepLUsage(used: used, limit: limit)
    }
}
