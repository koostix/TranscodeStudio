import CoreFoundation
import Foundation

public struct DetectedDecodedText: Sendable, Equatable {
    public let text: String
    public let encodingName: String
}

public enum TextEncodingDetector {
    public static func decode(_ data: Data) -> DetectedDecodedText {
        // 1. BOM checks
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            if let s = String(data: data.dropFirst(3), encoding: .utf8) {
                return DetectedDecodedText(text: s, encodingName: "UTF-8-BOM")
            }
        }
        if data.starts(with: [0xFF, 0xFE]) {
            if let s = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) {
                return DetectedDecodedText(text: s, encodingName: "UTF-16LE")
            }
        }
        if data.starts(with: [0xFE, 0xFF]) {
            if let s = String(data: data.dropFirst(2), encoding: .utf16BigEndian) {
                return DetectedDecodedText(text: s, encodingName: "UTF-16BE")
            }
        }

        // 2. Strict UTF-8 check
        if let utf8 = String(data: data, encoding: .utf8) {
            return DetectedDecodedText(text: utf8, encodingName: "UTF-8")
        }

        // 3. Score legacy encodings (CP1251, Shift-JIS, GB18030, EUC-KR, Windows-1252, ISO-8859-1)
        let candidates: [(String.Encoding, String)] = [
            (.windowsCP1251, "Windows-1251"),
            (.shiftJIS, "Shift-JIS"),
            (cfEncoding(CFStringEncodings.GB_18030_2000), "GB18030"),
            (cfEncoding(CFStringEncodings.EUC_KR), "EUC-KR"),
            (.windowsCP1252, "Windows-1252"),
            (.isoLatin1, "ISO-8859-1")
        ]

        var bestText: String?
        var bestName = "ISO-8859-1"
        var bestScore = Int.min

        for (enc, name) in candidates {
            guard let decoded = String(data: data, encoding: enc) else { continue }
            let s = scoreDecodedText(decoded, encodingName: name)
            if s > bestScore {
                bestScore = s
                bestText = decoded
                bestName = name
            }
        }

        return DetectedDecodedText(
            text: bestText ?? String(decoding: data, as: UTF8.self),
            encodingName: bestName
        )
    }

    private static func cfEncoding(_ cfEnc: CFStringEncodings) -> String.Encoding {
        let nsRaw = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEnc.rawValue))
        return String.Encoding(rawValue: nsRaw)
    }

    private static func scoreDecodedText(_ text: String, encodingName: String) -> Int {
        var score = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v == 0xFFFD {
                score -= 100
                continue
            }
            if v < 0x80 {
                if v == 0x09 || v == 0x0A || v == 0x0D || (v >= 0x20 && v <= 0x7E) {
                    score += 1
                } else {
                    score -= 10
                }
            } else if v == 0x0401 || v == 0x0451 || (0x0410...0x044F).contains(v) { // Standard Cyrillic А-Я, а-я, Ё, ё
                score += (encodingName == "Windows-1251") ? 6 : 1
            } else if (0x0400...0x04FF).contains(v) { // Extended/rare Cyrillic (common Shift-JIS lead byte collisions in CP1251)
                score += (encodingName == "Windows-1251") ? -8 : 0
            } else if (0x3040...0x30FF).contains(v) { // Hiragana / Katakana (2-byte Shift-JIS)
                score += (encodingName == "Shift-JIS") ? 14 : 1
            } else if (0x4E00...0x9FFF).contains(v) { // CJK Unified (2-byte)
                score += (encodingName == "Shift-JIS" || encodingName == "GB18030") ? 10 : 1
            } else if (0xAC00...0xD7AF).contains(v) { // Hangul (2-byte)
                score += (encodingName == "EUC-KR") ? 14 : 1
            } else if (0x00A0...0x00FF).contains(v) { // Latin-1 supplement
                score += (encodingName == "Windows-1252" || encodingName == "ISO-8859-1") ? 2 : -1
            } else {
                score -= 4
            }
        }
        return score
    }
}
