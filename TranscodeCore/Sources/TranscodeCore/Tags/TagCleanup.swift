import CoreFoundation
import Foundation

public enum LegacyTextEncoding: String, CaseIterable, Sendable {
    case windowsCP1251 = "Windows-1251 (Cyrillic)"
    case shiftJIS = "Shift-JIS (Japanese)"
    case gb18030 = "GB18030 (Chinese)"
    case windowsCP1252 = "Windows-1252 (Western)"
}

public enum TagCaseStyle: String, CaseIterable, Sendable {
    case titleCase = "Title Case"
    case uppercase = "UPPERCASE"
    case lowercase = "lowercase"
    case sentenceCase = "Sentence case"
}

public enum TagCleanup {
    private static let minorWords: Set<String> = [
        "a", "an", "the", "and", "but", "or", "for", "nor",
        "on", "at", "to", "from", "by", "of", "in", "with"
    ]

    /// Re-interprets mojibake strings (bytes decoded as ISO-8859-1) into proper Unicode using `sourceEncoding`.
    public static func fixLegacyEncoding(_ text: String, sourceEncoding: LegacyTextEncoding) -> String {
        guard let rawBytes = text.data(using: .isoLatin1) else {
            return text
        }
        let targetEnc: String.Encoding
        switch sourceEncoding {
        case .windowsCP1251: targetEnc = .windowsCP1251
        case .shiftJIS: targetEnc = .shiftJIS
        case .gb18030:
            let raw = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            targetEnc = String.Encoding(rawValue: raw)
        case .windowsCP1252: targetEnc = .windowsCP1252
        }
        return String(data: rawBytes, encoding: targetEnc) ?? text
    }

    /// Transliterates non-Latin scripts (Cyrillic, Greek, Japanese, Korean, Arabic, etc.) to Latin ASCII.
    public static func transliterateToLatin(_ text: String) -> String {
        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        return mutable as String
    }

    public static func changeCase(_ text: String, style: TagCaseStyle) -> String {
        switch style {
        case .uppercase:
            return text.localizedUppercase
        case .lowercase:
            return text.localizedLowercase
        case .sentenceCase:
            let lower = text.localizedLowercase
            guard let first = lower.first else { return lower }
            return String(first).localizedUppercase + lower.dropFirst()
        case .titleCase:
            let words = text.split(separator: " ", omittingEmptySubsequences: false)
            return words.enumerated().map { idx, word in
                let s = String(word)
                let low = s.localizedLowercase
                if idx > 0 && idx < words.count - 1 && minorWords.contains(low) {
                    return low
                }
                return s.localizedCapitalized
            }.joined(separator: " ")
        }
    }

    public static func normalizeWhitespace(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let components = trimmed.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return components.joined(separator: " ")
    }

    public static func stripCharacters(_ text: String, characters: String) -> String {
        let set = CharacterSet(charactersIn: characters)
        return String(text.unicodeScalars.filter { !set.contains($0) })
    }

    public static func findAndReplace(
        in text: String,
        find: String,
        replace: String,
        useRegex: Bool,
        caseSensitive: Bool
    ) -> String {
        guard !find.isEmpty else { return text }
        if useRegex {
            let opts: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
            guard let regex = try? NSRegularExpression(pattern: find, options: opts) else {
                return text
            }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: replace)
        } else {
            let opts: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
            return text.replacingOccurrences(of: find, with: replace, options: opts)
        }
    }
}
