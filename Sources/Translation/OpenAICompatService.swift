import Foundation

/// Any OpenAI-compatible chat-completions endpoint (DeepSeek, OpenRouter,
/// Cerebras, a local llama.cpp server, ...). This provider gets the previous
/// translation and recent context, which is what makes the subtitle line
/// self-revise instead of flickering between full retranslations.
final class OpenAICompatService {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct ChatRequest: Encodable {
        let model: String
        let temperature: Double
        let messages: [Message]
        let stream: Bool
    }

    struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }
            let message: Message
        }
        let choices: [Choice]
    }

    func translate(
        _ text: String,
        sourceName: String,
        targetName: String,
        previous: String?,
        context: [(source: String, translation: String)],
        baseURL: String,
        model: String,
        apiKey: String
    ) async throws -> String {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.missingAPIKey
        }

        let endpoint = try makeEndpoint(baseURL)
        let system = """
        You are a real-time subtitle translator. Translate from \(sourceName) to \(targetName).
        Rules:
        - Output ONLY the translation. No quotes, prefixes, explanations, or language labels.
        - The source is a live ASR hypothesis and may be an incomplete sentence. Translate only what is present.
        - Do not invent missing words. Do not add a sentence-ending period unless the source has one.
        - If a previous translation is supplied and its wording is still correct for the updated source, preserve the correct prefix and revise only what changed.
        - Keep the result concise and natural for subtitles.
        """

        var user = ""
        if !context.isEmpty {
            user += "Recent context (older first):\n"
            for pair in context {
                user += "S: \(pair.source)\nT: \(pair.translation)\n"
            }
            user += "\n"
        }
        if let previous, !previous.isEmpty {
            user += "Previous translation of the current line:\n\(previous)\n\n"
        }
        user += "Current source:\n\(text)\n"

        let payload = ChatRequest(
            model: model,
            temperature: 0.1,
            messages: [
                Message(role: "system", content: system),
                Message(role: "user", content: user)
            ],
            stream: false
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw TranslationError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content else {
            throw TranslationError.emptyResponse
        }

        let cleaned = clean(content)
        guard !cleaned.isEmpty else { throw TranslationError.emptyResponse }
        return cleaned
    }

    private func makeEndpoint(_ baseURL: String) throws -> URL {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { throw TranslationError.invalidURL }
        if base.hasSuffix("/chat/completions") {
            guard let url = URL(string: base) else { throw TranslationError.invalidURL }
            return url
        }
        while base.hasSuffix("/") { base.removeLast() }
        base += "/chat/completions"
        guard let url = URL(string: base) else { throw TranslationError.invalidURL }
        return url
    }

    private func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["Translation:", "翻译：", "译文：", "Translated text:"]
        for prefix in prefixes where text.lowercased().hasPrefix(prefix.lowercased()) {
            text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.count >= 2,
           let first = text.first, let last = text.last,
           (first == "\"" && last == "\"") || (first == "“" && last == "”") {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }
}
