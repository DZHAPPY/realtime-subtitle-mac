import Foundation

enum LanguageCatalog {
    static let fallbackSources: [LanguageOption] = [
        .init(id: "en-US", name: "English (US)"),
        .init(id: "ja-JP", name: "日本語"),
        .init(id: "zh-CN", name: "简体中文"),
        .init(id: "ko-KR", name: "한국어"),
        .init(id: "es-ES", name: "Español"),
        .init(id: "fr-FR", name: "Français"),
        .init(id: "de-DE", name: "Deutsch"),
        .init(id: "pt-BR", name: "Português"),
        .init(id: "ru-RU", name: "Русский"),
        .init(id: "it-IT", name: "Italiano")
    ]

    static func options(from locales: [Locale]) -> [LanguageOption] {
        let preferred = [
            "en-US", "ja-JP", "zh-CN", "zh-TW", "ko-KR",
            "es-ES", "fr-FR", "de-DE", "pt-BR", "ru-RU", "it-IT",
            "ar-SA", "hi-IN", "th-TH", "vi-VN", "tr-TR", "nl-NL", "pl-PL"
        ]

        var seen = Set<String>()
        var result: [LanguageOption] = []
        for id in preferred {
            guard let locale = locales.first(where: { normalize($0.identifier) == id }) else { continue }
            let normalized = normalize(locale.identifier)
            guard seen.insert(normalized).inserted else { continue }
            result.append(LanguageOption(id: normalized, name: displayName(normalized)))
        }

        for locale in locales.sorted(by: { $0.identifier < $1.identifier }) {
            let normalized = normalize(locale.identifier)
            guard seen.insert(normalized).inserted else { continue }
            result.append(LanguageOption(id: normalized, name: displayName(normalized)))
        }
        return result
    }

    static func normalize(_ identifier: String) -> String {
        identifier.replacingOccurrences(of: "_", with: "-")
    }

    static func displayName(_ identifier: String) -> String {
        if let name = Locale.current.localizedString(forIdentifier: identifier) {
            return name
        }
        return identifier
    }

    static func normalizedSource(_ identifier: String) -> String {
        identifier.split(separator: "-").first.map(String.init) ?? identifier
    }

    static func googleCode(for identifier: String) -> String {
        let lower = identifier.lowercased()
        if lower.hasPrefix("zh-hant") || lower.contains("-tw") || lower.contains("-hk") {
            return "zh-TW"
        }
        if lower.hasPrefix("zh") {
            return "zh-CN"
        }
        return normalizedSource(identifier)
    }

    static func promptName(for identifier: String) -> String {
        let english = Locale(identifier: "en_US").localizedString(forIdentifier: identifier) ?? identifier
        return english
    }

    /// Target-language names used by the Hy-MT3/StreamRevise prompt template.
    static func chineseName(for identifier: String) -> String {
        let lower = identifier.lowercased()
        if lower.hasPrefix("zh") {
            let traditional = lower.contains("tw") || lower.contains("hk") || lower.contains("hant")
            return traditional ? "繁体中文" : "中文"
        }
        let base = normalizedSource(identifier)
        let names: [String: String] = [
            "en": "英语",
            "ja": "日语",
            "ko": "韩语",
            "fr": "法语",
            "de": "德语",
            "es": "西班牙语",
            "ru": "俄语",
            "pt": "葡萄牙语",
            "it": "意大利语",
            "ar": "阿拉伯语",
            "th": "泰语",
            "vi": "越南语",
            "id": "印尼语",
            "tr": "土耳其语",
            "nl": "荷兰语",
            "pl": "波兰语",
            "uk": "乌克兰语",
            "yue": "粤语"
        ]
        return names[base] ?? promptName(for: identifier)
    }
}
