import Foundation

/// Free Google web endpoints, used as the zero-configuration provider.
///
/// `clients5.google.com/translate_a/t` is the endpoint used by Google's own
/// dictionary/Chrome extension and is much less aggressively throttled than
/// the older `translate_a/single` endpoint. The older endpoint is kept as a
/// fallback, and all requests are serialized to avoid hammering either one.
final class GoogleTranslateService {
    private actor Gate {
        private var nextAllowed = Date.distantPast

        func acquire() async {
            let now = Date()
            let delay = nextAllowed.timeIntervalSince(now)
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            nextAllowed = Date().addingTimeInterval(0.4)
        }
    }

    private let gate = Gate()

    func translate(_ text: String, source: String, target: String) async throws -> String {
        var lastError: Error = TranslationError.invalidResponse

        for attempt in 0..<3 {
            await gate.acquire()
            do {
                return try await requestClients5(text, source: source, target: target)
            } catch {
                lastError = error
                if shouldRetry(error), attempt < 2 {
                    try? await Task.sleep(nanoseconds: UInt64((attempt + 1) * 900_000_000))
                    continue
                }
                break
            }
        }

        for attempt in 0..<2 {
            await gate.acquire()
            do {
                return try await requestGTX(text, source: source, target: target)
            } catch {
                lastError = error
                if shouldRetry(error), attempt < 1 {
                    try? await Task.sleep(nanoseconds: UInt64((attempt + 1) * 1_200_000_000))
                    continue
                }
                break
            }
        }

        throw lastError
    }

    private func shouldRetry(_ error: Error) -> Bool {
        if case TranslationError.http(let code, _) = error {
            return code == 429 || code >= 500
        }
        if case TranslationError.invalidResponse = error { return true }
        return false
    }

    private func requestClients5(_ text: String, source: String, target: String) async throws -> String {
        var components = URLComponents(string: "https://clients5.google.com/translate_a/t")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: source),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = components?.url else { throw TranslationError.invalidURL }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("RealtimeSubtitleMac/0.1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw TranslationError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [Any] else {
            throw TranslationError.invalidResponse
        }

        let pieces = root.compactMap { $0 as? String }
        let result = pieces.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw TranslationError.emptyResponse }
        return result
    }

    private func requestGTX(_ text: String, source: String, target: String) async throws -> String {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: source),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = components?.url else { throw TranslationError.invalidURL }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("RealtimeSubtitleMac/0.1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw TranslationError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            throw TranslationError.invalidResponse
        }

        var result = ""
        for segment in segments {
            if let parts = segment as? [Any], let translated = parts.first as? String {
                result += translated
            }
        }
        let cleaned = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw TranslationError.emptyResponse }
        return cleaned
    }
}
