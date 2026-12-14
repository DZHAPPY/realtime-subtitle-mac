import Foundation

enum TextNormalizer {
    /// Apple's transcriber sometimes inserts a space before CJK punctuation or
    /// between CJK characters. Subtitles read better without those spaces.
    static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return text }

        text = text.replacingOccurrences(
            of: "\\s+([，。！？、；：])",
            with: "$1",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: "([\\p{Han}\\p{Hiragana}\\p{Katakana}])\\s+([\\p{Han}\\p{Hiragana}\\p{Katakana}])",
            with: "$1$2",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: "([\\p{Han}\\p{Hiragana}\\p{Katakana}])\\s+([，。！？、；：])",
            with: "$1$2",
            options: .regularExpression
        )
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
