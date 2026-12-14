import Foundation

enum TranslationError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case invalidResponse
    case emptyResponse
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "还没有保存 API Key。请在设置里填写并保存。"
        case .invalidURL:
            return "翻译接口地址无效。"
        case .invalidResponse:
            return "翻译接口返回了无法解析的内容。"
        case .emptyResponse:
            return "翻译接口返回为空。"
        case .http(let code, let body):
            if code == 429 {
                return "翻译请求被限流（HTTP 429）。请稍等几秒，或在设置里切换到 OpenAI 兼容 API。"
            }
            let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().contains("<html") {
                return "翻译请求失败（HTTP \(code)）。该接口可能被网络拦截，建议切换到 OpenAI 兼容 API。"
            }
            return "翻译请求失败（HTTP \(code)）\(trimmed.isEmpty ? "" : "：\(trimmed.prefix(180))")"
        }
    }
}

final class TranslationManager {
    private let google = GoogleTranslateService()
    private let openAI = OpenAICompatService()

    @MainActor
    func translate(
        text: String,
        sourceLocale: String,
        targetLocale: String,
        previous: String?,
        isFinal: Bool,
        context: [(source: String, translation: String)],
        settings: AppSettings
    ) async throws -> String {
        if !settings.needsTranslation {
            return text
        }

        switch settings.provider {
        case .local:
            return try await LocalTranslationService.shared.translate(
                text: text,
                targetLocale: targetLocale,
                previous: previous,
                isFinal: isFinal,
                context: context.map { $0.source }
            )

        case .google:
            do {
                return try await google.translate(
                    text,
                    source: LanguageCatalog.googleCode(for: sourceLocale),
                    target: LanguageCatalog.googleCode(for: targetLocale)
                )
            } catch {
                // If the free endpoint is blocked/throttled and the user has
                // already saved an API key, fall through to it automatically.
                let key = KeychainStore.get("openAIKey") ?? ""
                if !key.isEmpty {
                    return try await openAI.translate(
                        text,
                        sourceName: LanguageCatalog.promptName(for: sourceLocale),
                        targetName: LanguageCatalog.promptName(for: targetLocale),
                        previous: previous,
                        context: context,
                        baseURL: settings.openAIBaseURL,
                        model: settings.openAIModel,
                        apiKey: key
                    )
                }
                throw error
            }

        case .openAI:
            let key = KeychainStore.get("openAIKey") ?? ""
            return try await openAI.translate(
                text,
                sourceName: LanguageCatalog.promptName(for: sourceLocale),
                targetName: LanguageCatalog.promptName(for: targetLocale),
                previous: previous,
                context: context,
                baseURL: settings.openAIBaseURL,
                model: settings.openAIModel,
                apiKey: key
            )
        }
    }
}
