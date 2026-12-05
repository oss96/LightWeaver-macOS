import Foundation

/// Maps a track's language tag (ISO 639-1/-2, optionally with a region suffix) to a
/// two-letter uppercase badge for overlay track popups ("deu"/"ger" → "DE").
public enum LanguageBadge {
    // ISO 639-2 bibliographic codes commonly stored in Matroska/MP4
    private static let bibliographic: [String: String] = [
        "alb": "sq", "arm": "hy", "baq": "eu", "bur": "my", "chi": "zh",
        "cze": "cs", "dut": "nl", "fre": "fr", "geo": "ka", "ger": "de",
        "gre": "el", "ice": "is", "mac": "mk", "mao": "mi", "may": "ms",
        "per": "fa", "rum": "ro", "slo": "sk", "tib": "bo", "wel": "cy",
    ]

    private static let standardThreeToTwo: [String: String] = [
        "eng": "en", "deu": "de", "jpn": "ja", "fra": "fr", "spa": "es",
        "ita": "it", "por": "pt", "nld": "nl", "pol": "pl", "rus": "ru",
        "ukr": "uk", "tur": "tr", "ara": "ar", "zho": "zh", "kor": "ko",
        "hin": "hi", "swe": "sv", "nor": "no", "dan": "da", "fin": "fi",
        "ces": "cs", "hun": "hu", "ell": "el", "heb": "he", "tha": "th",
        "vie": "vi", "ind": "id", "ron": "ro",
    ]

    /// Badge for a language tag, or "" when there is nothing sensible to show.
    public static func forTag(_ lang: String?) -> String {
        guard let lang, !lang.isEmpty else { return "" }
        let code = lang.split(whereSeparator: { $0 == "-" || $0 == "_" })
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""

        switch code.count {
        case 2:
            return isAsciiLetter(code) ? code.uppercased() : ""
        case 3:
            if ["und", "mul", "zxx", "mis"].contains(code) { return "" }
            if let bib = bibliographic[code] {
                return bib.uppercased()
            }
            if let two = standardThreeToTwo[code] {
                return two.uppercased()
            }
            if let two = Locale(identifier: code).language.languageCode?.identifier,
               two.count == 2, isAsciiLetter(two) {
                return two.uppercased()
            }
            return ""
        default:
            return ""
        }
    }

    private static func isAsciiLetter(_ str: String) -> Bool {
        str.allSatisfy { ($0 >= "a" && $0 <= "z") || ($0 >= "A" && $0 <= "Z") }
    }
}

/// Equivalence matching between track language tags and user preferences, plus
/// curated dropdown options.
public enum Languages {
    public struct Option: Equatable, Hashable, Sendable, CustomStringConvertible {
        public let code: String
        public let displayName: String
        public var description: String { displayName }

        public init(code: String, displayName: String) {
            self.code = code
            self.displayName = displayName
        }
    }

    /// "None" (empty code = no preference) followed by common languages (Languages.cs:17-48).
    public static let choices: [Option] = [
        Option(code: "", displayName: "None"),
        Option(code: "eng", displayName: "English (eng)"),
        Option(code: "deu", displayName: "German (deu)"),
        Option(code: "jpn", displayName: "Japanese (jpn)"),
        Option(code: "fra", displayName: "French (fra)"),
        Option(code: "spa", displayName: "Spanish (spa)"),
        Option(code: "ita", displayName: "Italian (ita)"),
        Option(code: "por", displayName: "Portuguese (por)"),
        Option(code: "nld", displayName: "Dutch (nld)"),
        Option(code: "pol", displayName: "Polish (pol)"),
        Option(code: "rus", displayName: "Russian (rus)"),
        Option(code: "ukr", displayName: "Ukrainian (ukr)"),
        Option(code: "tur", displayName: "Turkish (tur)"),
        Option(code: "ara", displayName: "Arabic (ara)"),
        Option(code: "zho", displayName: "Chinese (zho)"),
        Option(code: "kor", displayName: "Korean (kor)"),
        Option(code: "hin", displayName: "Hindi (hin)"),
        Option(code: "swe", displayName: "Swedish (swe)"),
        Option(code: "nor", displayName: "Norwegian (nor)"),
        Option(code: "dan", displayName: "Danish (dan)"),
        Option(code: "fin", displayName: "Finnish (fin)"),
        Option(code: "ces", displayName: "Czech (ces)"),
        Option(code: "hun", displayName: "Hungarian (hun)"),
        Option(code: "ell", displayName: "Greek (ell)"),
        Option(code: "heb", displayName: "Hebrew (heb)"),
        Option(code: "tha", displayName: "Thai (tha)"),
        Option(code: "vie", displayName: "Vietnamese (vie)"),
        Option(code: "ind", displayName: "Indonesian (ind)"),
        Option(code: "ron", displayName: "Romanian (ron)"),
    ]

    /// True when a track's language tag denotes the preferred language.
    /// Canonicalizes both sides via LanguageBadge (two-letter form, bibliographic
    /// twins included); unmappable tags fall back to prefix comparison (Languages.cs:54-63).
    public static func matches(_ trackLang: String?, _ preference: String?) -> Bool {
        guard let trackLang, !trackLang.isEmpty,
              let preference, !preference.isEmpty else {
            return false
        }
        let trackBadge = LanguageBadge.forTag(trackLang)
        let prefBadge = LanguageBadge.forTag(preference)
        if !trackBadge.isEmpty && !prefBadge.isEmpty {
            return trackBadge == prefBadge
        }
        return trackLang.lowercased().hasPrefix(preference.lowercased())
    }
}
