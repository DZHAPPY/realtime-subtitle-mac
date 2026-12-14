import Foundation

enum SentenceSplitter {
    private static let hardEndings: Set<Character> = ["。", "！", "？", "!", "?", "…"]
    private static let closing: Set<Character> = ["”", "’", "）", ")", "]", "】", "」", "』", "\"", "'"]

    /// Splits text into sentence-like chunks. English periods are only treated
    /// as endings when followed by whitespace/end, and simple abbreviations are
    /// left alone. This is deliberately conservative: a wrong split is more
    /// visible than a late one.
    static func split(_ text: String) -> [String] {
        let chars = Array(text)
        guard !chars.isEmpty else { return [] }

        var result: [String] = []
        var start = 0
        var i = 0

        while i < chars.count {
            let c = chars[i]
            var isEnd = hardEndings.contains(c)

            if c == "." {
                let next = i + 1 < chars.count ? chars[i + 1] : " "
                let prev = i > 0 ? chars[i - 1] : " "
                let prev2 = i > 1 ? chars[i - 2] : " "
                let followedByBoundary = next == " " || next == "\n" || next == "\t" || i == chars.count - 1
                let tokenStart = tokenStartIndex(before: i, in: chars)
                let token = String(chars[tokenStart..<i]).lowercased()
                let looksLikeAbbreviation = isAbbreviation(token) || (prev.isUppercase && (prev2 == " " || i == 1))
                let looksLikeDecimal = prev.isNumber && next.isNumber
                if followedByBoundary && !looksLikeAbbreviation && !looksLikeDecimal {
                    isEnd = true
                }
            }

            if isEnd {
                var end = i + 1
                while end < chars.count, closing.contains(chars[end]) {
                    end += 1
                }
                let sentence = String(chars[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !sentence.isEmpty {
                    result.append(sentence)
                }
                start = end
                i = end
            } else {
                i += 1
            }
        }

        if start < chars.count {
            let rest = String(chars[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty {
                result.append(rest)
            }
        }

        return result
    }

    private static func tokenStartIndex(before index: Int, in chars: [Character]) -> Int {
        var start = index
        while start > 0 {
            let previous = chars[start - 1]
            if previous == " " || previous == "\n" || previous == "\t" {
                break
            }
            start -= 1
        }
        return start
    }

    private static func isAbbreviation(_ token: String) -> Bool {
        let abbreviations: Set<String> = [
            "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "etc",
            "e.g", "i.e", "u.s", "u.s.a", "a.m", "p.m", "no", "vol", "fig",
            "approx", "dept", "est", "inc", "ltd", "co", "corp", "mt", "ft"
        ]
        if abbreviations.contains(token) { return true }
        if token.count == 1, token.first?.isUppercase == true { return true }
        if !token.isEmpty, token.allSatisfy({ $0.isUppercase || $0 == "." }) { return true }
        return false
    }

    /// Breaks an over-long tail at a whitespace/CJK boundary so a single row
    /// cannot grow without bound when the recognizer does not finalize.
    static func splitLongTail(_ text: String, limit: Int = 120) -> (head: String, tail: String)? {
        guard text.count > limit else { return nil }

        let chars = Array(text)
        let searchStart = max(0, limit - 40)
        var cut: Int?

        var i = chars.count - 1
        while i >= searchStart {
            let c = chars[i]
            if c == " " || c == "\n" || c == "，" || c == "," || c == "、" || c == "；" || c == ";" {
                cut = i + 1
                break
            }
            i -= 1
        }

        guard let cut, cut > 0, cut < chars.count else { return nil }
        let head = String(chars[0..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = String(chars[cut...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !head.isEmpty, !tail.isEmpty else { return nil }
        return (head, tail)
    }
}
