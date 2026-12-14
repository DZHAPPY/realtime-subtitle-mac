import Foundation

enum AudioSource: String, CaseIterable, Codable, Identifiable {
    case system
    case microphone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "系统音频"
        case .microphone: return "麦克风"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "speaker.wave.2.fill"
        case .microphone: return "mic.fill"
        }
    }

    var hint: String {
        switch self {
        case .system: return "捕获整台 Mac 正在播放的声音（视频、会议、游戏）"
        case .microphone: return "捕获当前默认输入设备的声音"
        }
    }
}

enum TranslationProvider: String, CaseIterable, Codable, Identifiable {
    case local
    case google
    case openAI

    var id: String { rawValue }

    var title: String {
        switch self {
        case .local: return "本地模型"
        case .google: return "Google"
        case .openAI: return "OpenAI 兼容"
        }
    }
}

struct AppSettings: Codable, Equatable {
    var audioSource: AudioSource = .system
    var sourceLocale: String = "en-US"
    var targetLocale: String = "zh-CN"
    var provider: TranslationProvider = .local
    var openAIBaseURL: String = "https://api.deepseek.com/v1"
    var openAIModel: String = "deepseek-chat"
    var showOriginal: Bool = true
    var fontSize: Double = 28
    var backgroundOpacity: Double = 0.62
    var maxRows: Int = 3
    var overlayWidth: Double = 900
    var clickThrough: Bool = false
    var use7BFinalPolish: Bool = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case audioSource, sourceLocale, targetLocale, provider
        case openAIBaseURL, openAIModel, showOriginal, fontSize
        case backgroundOpacity, maxRows, overlayWidth, clickThrough
        case use7BFinalPolish
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        audioSource = try c.decodeIfPresent(AudioSource.self, forKey: .audioSource) ?? defaults.audioSource
        sourceLocale = try c.decodeIfPresent(String.self, forKey: .sourceLocale) ?? defaults.sourceLocale
        targetLocale = try c.decodeIfPresent(String.self, forKey: .targetLocale) ?? defaults.targetLocale
        provider = try c.decodeIfPresent(TranslationProvider.self, forKey: .provider) ?? defaults.provider
        openAIBaseURL = try c.decodeIfPresent(String.self, forKey: .openAIBaseURL) ?? defaults.openAIBaseURL
        openAIModel = try c.decodeIfPresent(String.self, forKey: .openAIModel) ?? defaults.openAIModel
        showOriginal = try c.decodeIfPresent(Bool.self, forKey: .showOriginal) ?? defaults.showOriginal
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? defaults.fontSize
        backgroundOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? defaults.backgroundOpacity
        maxRows = try c.decodeIfPresent(Int.self, forKey: .maxRows) ?? defaults.maxRows
        overlayWidth = try c.decodeIfPresent(Double.self, forKey: .overlayWidth) ?? defaults.overlayWidth
        clickThrough = try c.decodeIfPresent(Bool.self, forKey: .clickThrough) ?? defaults.clickThrough
        use7BFinalPolish = try c.decodeIfPresent(Bool.self, forKey: .use7BFinalPolish) ?? defaults.use7BFinalPolish
    }

    var sourceBase: String {
        sourceLocale.split(separator: "-").first.map(String.init) ?? sourceLocale
    }

    var targetBase: String {
        targetLocale.split(separator: "-").first.map(String.init) ?? targetLocale
    }

    var needsTranslation: Bool {
        let s = sourceLocale.lowercased()
        let t = targetLocale.lowercased()
        if s.hasPrefix("zh") && t.hasPrefix("zh") {
            let sTraditional = s.contains("tw") || s.contains("hk") || s.contains("hant")
            let tTraditional = t.contains("tw") || t.contains("hk") || t.contains("hant")
            return sTraditional != tTraditional
        }
        return sourceBase != targetBase
    }
}

struct SubtitleRow: Identifiable, Equatable {
    let id: UUID
    var source: String
    var translation: String
    var isFinal: Bool
    var sourceRevision: Int
    var translationRevision: Int
    var translatedSource: String
    var isPolished: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        source: String,
        translation: String = "",
        isFinal: Bool = false,
        sourceRevision: Int = 0,
        translationRevision: Int = 0,
        translatedSource: String = "",
        isPolished: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.source = source
        self.translation = translation
        self.isFinal = isFinal
        self.sourceRevision = sourceRevision
        self.translationRevision = translationRevision
        self.translatedSource = translatedSource
        self.isPolished = isPolished
        self.createdAt = createdAt
    }
}

struct LanguageOption: Identifiable, Hashable {
    let id: String
    let name: String

    static let targets: [LanguageOption] = [
        .init(id: "zh-CN", name: "简体中文"),
        .init(id: "zh-TW", name: "繁體中文"),
        .init(id: "en", name: "English"),
        .init(id: "ja", name: "日本語"),
        .init(id: "ko", name: "한국어"),
        .init(id: "es", name: "Español"),
        .init(id: "fr", name: "Français"),
        .init(id: "de", name: "Deutsch"),
        .init(id: "pt", name: "Português"),
        .init(id: "ru", name: "Русский"),
        .init(id: "it", name: "Italiano"),
        .init(id: "ar", name: "العربية"),
        .init(id: "hi", name: "हिन्दी"),
        .init(id: "th", name: "ไทย"),
        .init(id: "vi", name: "Tiếng Việt"),
        .init(id: "tr", name: "Türkçe"),
        .init(id: "nl", name: "Nederlands"),
        .init(id: "pl", name: "Polski"),
        .init(id: "uk", name: "Українська")
    ]

    static func name(for identifier: String) -> String {
        if let target = targets.first(where: { $0.id == identifier }) {
            return target.name
        }
        return Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    static func englishName(for identifier: String) -> String {
        Locale(identifier: "en_US").localizedString(forIdentifier: identifier) ?? identifier
    }
}
