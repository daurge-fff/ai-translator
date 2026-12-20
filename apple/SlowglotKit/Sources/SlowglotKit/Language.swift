import Foundation

/// One language offered by the translator.
///
/// `name` is the English name and comes first everywhere: it is the one label
/// every user recognises. `nativeName` is how speakers write it themselves and
/// is shown underneath. `regionalVariant` is forwarded to the backend so it can
/// say "soccer" for `en-US` and "football" for `en-UK`.
public struct Language: Identifiable, Hashable, Sendable, Codable {
    public var id: String { code }

    /// API value: `Auto`, `en-US`, `ru`, …
    public let code: String
    public let name: String
    public let nativeName: String
    /// Flag emoji, empty for auto-detect. Rendered as text, never as an image.
    public let flag: String
    public let regionalVariant: String?

    public init(code: String, name: String, nativeName: String, flag: String, regionalVariant: String? = nil) {
        self.code = code
        self.name = name
        self.nativeName = nativeName
        self.flag = flag
        self.regionalVariant = regionalVariant
    }

    public var isAuto: Bool { code == Self.auto.code }

    /// True when the query matches either name or the code, ignoring case.
    public func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return true }
        return name.lowercased().contains(needle)
            || nativeName.lowercased().contains(needle)
            || code.lowercased().contains(needle)
    }

    /// What the backend should receive in `targetLang`. The paginated picker
    /// shows the same string the API expects, so nothing is translated twice.
    public var apiValue: String { code }

    /// The BCP-47 identifier a system voice expects. `AVSpeechSynthesisVoice`
    /// understands `ru-RU` but not `en-UK`, and `Auto` has no voice at all.
    public var speechLocale: String {
        switch code {
        case "Auto": return "en-US"
        // The catalogue uses `en-UK`; the voice catalogue uses `en-GB`.
        case "en-UK": return "en-GB"
        default: break
        }
        if code.contains("-") { return code }
        switch code {
        case "ru": return "ru-RU"
        case "en": return "en-US"
        case "de": return "de-DE"
        case "fr": return "fr-FR"
        case "es": return "es-ES"
        case "it": return "it-IT"
        case "pt": return "pt-PT"
        case "pt-PT": return "pt-PT"
        case "zh-CN": return "zh-CN"
        case "ja": return "ja-JP"
        case "ko": return "ko-KR"
        case "ar": return "ar-SA"
        case "tr": return "tr-TR"
        case "uk": return "uk-UA"
        case "pl": return "pl-PL"
        case "nl": return "nl-NL"
        case "hi": return "hi-IN"
        case "he": return "he-IL"
        case "sv": return "sv-SE"
        case "da": return "da-DK"
        case "fi": return "fi-FI"
        case "no": return "nb-NO"
        case "cs": return "cs-CZ"
        case "el": return "el-GR"
        case "hu": return "hu-HU"
        case "ro": return "ro-RO"
        case "bg": return "bg-BG"
        case "sk": return "sk-SK"
        case "hr": return "hr-HR"
        case "sr": return "sr-RS"
        case "sl": return "sl-SI"
        case "ca": return "ca-ES"
        case "th": return "th-TH"
        case "vi": return "vi-VN"
        case "id": return "id-ID"
        case "ms": return "ms-MY"
        case "fil": return "fil-PH"
        case "sw": return "sw-KE"
        case "af": return "af-ZA"
        case "is": return "is-IS"
        case "lt": return "lt-LT"
        case "lv": return "lv-LV"
        case "et": return "et-EE"
        case "sq": return "sq-AL"
        case "mk": return "mk-MK"
        case "bs": return "bs-BA"
        case "mt": return "mt-MT"
        case "lb": return "lb-LU"
        case "fa": return "fa-IR"
        case "ur": return "ur-PK"
        case "bn": return "bn-BD"
        case "ta": return "ta-IN"
        case "te": return "te-IN"
        case "ml": return "ml-IN"
        case "kn": return "kn-IN"
        case "gu": return "gu-IN"
        case "mr": return "mr-IN"
        case "pa": return "pa-IN"
        case "am": return "am-ET"
        case "eu": return "eu-ES"
        case "gl": return "gl-ES"
        case "ga": return "ga-IE"
        case "cy": return "cy-GB"
        default: return "en-US"
        }
    }

    /// A label that fits a control: the native name without the region when the
    /// region is already obvious, otherwise the English name. "English (United
    /// States)" does not belong in a capsule next to another language.
    public var shortName: String {
        if isAuto { return name }
        return nativeDisplayName.isEmpty ? displayName : nativeDisplayName
    }

    /// The name shown in pickers and capsules. The canonical variant drops the
    /// region: the flag already says Portugal or the United States, and
    /// "Português (Portugal)" next to a Portuguese flag is noise. Other variants
    /// keep their region because that is the only thing separating them.
    public var displayName: String {
        switch code {
        case "en-US": "English"
        case "pt-PT": "Portuguese"
        default: name
        }
    }

    public var nativeDisplayName: String {
        switch code {
        case "en-US": "English"
        case "pt-PT": "Português"
        default: nativeName
        }
    }
}

public extension Language {
    static let auto = Language(code: "Auto", name: "Detect language", nativeName: "Automatic", flag: "")

    /// Ordered by reach first, then alphabetically — the same order the Flutter
    /// client used, so a history entry saved there still resolves.
    /// Auto-detect first, then every language in English alphabetical order.
    ///
    /// There is no "first language" for a reason: a list that starts with Russian
    /// tells a French user that the app was not built for them, and the same is
    /// true of any other order that puts one language above the rest.
    static let all: [Language] = {
        let catalogue: [Language] = [
            Language(code: "af", name: "Afrikaans", nativeName: "Afrikaans", flag: "🇿🇦"),
            Language(code: "sq", name: "Albanian", nativeName: "Shqip", flag: "🇦🇱"),
            Language(code: "am", name: "Amharic", nativeName: "አማርኛ", flag: "🇪🇹"),
            Language(code: "ar", name: "Arabic", nativeName: "العربية", flag: "🇸🇦"),
            Language(code: "ar-AE", name: "Arabic (United Arab Emirates)", nativeName: "العربية (الإمارات)", flag: "🇦🇪", regionalVariant: "AE"),
            Language(code: "ar-EG", name: "Arabic (Egypt)", nativeName: "العربية (مصر)", flag: "🇪🇬", regionalVariant: "EG"),
            Language(code: "hy", name: "Armenian", nativeName: "Հայերեն", flag: "🇦🇲"),
            Language(code: "az", name: "Azerbaijani", nativeName: "Azərbaycanca", flag: "🇦🇿"),
            Language(code: "eu", name: "Basque", nativeName: "Euskara", flag: "🇪🇸"),
            Language(code: "be", name: "Belarusian", nativeName: "Беларуская", flag: "🇧🇾"),
            Language(code: "bn", name: "Bengali", nativeName: "বাংলা", flag: "🇧🇩"),
            Language(code: "bs", name: "Bosnian", nativeName: "Bosanski", flag: "🇧🇦"),
            Language(code: "bg", name: "Bulgarian", nativeName: "Български", flag: "🇧🇬"),
            Language(code: "ca", name: "Catalan", nativeName: "Català", flag: "🇪🇸"),
            Language(code: "zh-CN", name: "Chinese (Simplified)", nativeName: "简体中文", flag: "🇨🇳"),
            Language(code: "zh-HK", name: "Chinese (Hong Kong)", nativeName: "繁體中文（香港）", flag: "🇭🇰", regionalVariant: "HK"),
            Language(code: "zh-TW", name: "Chinese (Traditional)", nativeName: "繁體中文", flag: "🇹🇼"),
            Language(code: "hr", name: "Croatian", nativeName: "Hrvatski", flag: "🇭🇷"),
            Language(code: "cs", name: "Czech", nativeName: "Čeština", flag: "🇨🇿"),
            Language(code: "da", name: "Danish", nativeName: "Dansk", flag: "🇩🇰"),
            Language(code: "nl", name: "Dutch", nativeName: "Nederlands", flag: "🇳🇱"),
            Language(code: "en-US", name: "English (United States)", nativeName: "English (US)", flag: "🇺🇸", regionalVariant: "US"),
            Language(code: "en-AU", name: "English (Australia)", nativeName: "English (AU)", flag: "🇦🇺", regionalVariant: "AU"),
            Language(code: "en-CA", name: "English (Canada)", nativeName: "English (CA)", flag: "🇨🇦", regionalVariant: "CA"),
            Language(code: "en-IN", name: "English (India)", nativeName: "English (IN)", flag: "🇮🇳", regionalVariant: "IN"),
            Language(code: "en-PH", name: "English (Philippines)", nativeName: "English (PH)", flag: "🇵🇭", regionalVariant: "PH"),
            Language(code: "en-UK", name: "English (United Kingdom)", nativeName: "English (UK)", flag: "🇬🇧", regionalVariant: "UK"),
            Language(code: "et", name: "Estonian", nativeName: "Eesti", flag: "🇪🇪"),
            Language(code: "fil", name: "Filipino", nativeName: "Filipino", flag: "🇵🇭"),
            Language(code: "fi", name: "Finnish", nativeName: "Suomi", flag: "🇫🇮"),
            Language(code: "fr", name: "French", nativeName: "Français", flag: "🇫🇷"),
            Language(code: "fr-BE", name: "French (Belgium)", nativeName: "Français (Belgique)", flag: "🇧🇪", regionalVariant: "BE"),
            Language(code: "fr-CA", name: "French (Canada)", nativeName: "Français (Canada)", flag: "🇨🇦", regionalVariant: "CA"),
            Language(code: "fr-CH", name: "French (Switzerland)", nativeName: "Français (Suisse)", flag: "🇨🇭", regionalVariant: "CH"),
            Language(code: "gl", name: "Galician", nativeName: "Galego", flag: "🇪🇸"),
            Language(code: "ka", name: "Georgian", nativeName: "ქართული", flag: "🇬🇪"),
            Language(code: "de", name: "German", nativeName: "Deutsch", flag: "🇩🇪"),
            Language(code: "de-AT", name: "German (Austria)", nativeName: "Deutsch (Österreich)", flag: "🇦🇹", regionalVariant: "AT"),
            Language(code: "de-CH", name: "German (Switzerland)", nativeName: "Deutsch (Schweiz)", flag: "🇨🇭", regionalVariant: "CH"),
            Language(code: "el", name: "Greek", nativeName: "Ελληνικά", flag: "🇬🇷"),
            Language(code: "gu", name: "Gujarati", nativeName: "ગુજરાતી", flag: "🇮🇳"),
            Language(code: "he", name: "Hebrew", nativeName: "עברית", flag: "🇮🇱"),
            Language(code: "hi", name: "Hindi", nativeName: "हिन्दी", flag: "🇮🇳"),
            Language(code: "hi-Latn", name: "Hindi (Latin script)", nativeName: "Hindi (Latin)", flag: "🇮🇳", regionalVariant: "Latn"),
            Language(code: "hu", name: "Hungarian", nativeName: "Magyar", flag: "🇭🇺"),
            Language(code: "is", name: "Icelandic", nativeName: "Íslenska", flag: "🇮🇸"),
            Language(code: "id", name: "Indonesian", nativeName: "Bahasa Indonesia", flag: "🇮🇩"),
            Language(code: "ga", name: "Irish", nativeName: "Gaeilge", flag: "🇮🇪"),
            Language(code: "it", name: "Italian", nativeName: "Italiano", flag: "🇮🇹"),
            Language(code: "ja", name: "Japanese", nativeName: "日本語", flag: "🇯🇵"),
            Language(code: "kn", name: "Kannada", nativeName: "ಕನ್ನಡ", flag: "🇮🇳"),
            Language(code: "kk", name: "Kazakh", nativeName: "Қазақша", flag: "🇰🇿"),
            Language(code: "ko", name: "Korean", nativeName: "한국어", flag: "🇰🇷"),
            Language(code: "lv", name: "Latvian", nativeName: "Latviešu", flag: "🇱🇻"),
            Language(code: "lt", name: "Lithuanian", nativeName: "Lietuvių", flag: "🇱🇹"),
            Language(code: "lb", name: "Luxembourgish", nativeName: "Lëtzebuergesch", flag: "🇱🇺"),
            Language(code: "mk", name: "Macedonian", nativeName: "Македонски", flag: "🇲🇰"),
            Language(code: "ms", name: "Malay", nativeName: "Bahasa Melayu", flag: "🇲🇾"),
            Language(code: "ml", name: "Malayalam", nativeName: "മലയാളം", flag: "🇮🇳"),
            Language(code: "mt", name: "Maltese", nativeName: "Malti", flag: "🇲🇹"),
            Language(code: "mr", name: "Marathi", nativeName: "मराठी", flag: "🇮🇳"),
            Language(code: "mn", name: "Mongolian", nativeName: "Монгол", flag: "🇲🇳"),
            Language(code: "no", name: "Norwegian", nativeName: "Norsk", flag: "🇳🇴"),
            Language(code: "fa", name: "Persian", nativeName: "فارسی", flag: "🇮🇷"),
            Language(code: "pl", name: "Polish", nativeName: "Polski", flag: "🇵🇱"),
            Language(code: "pt-PT", name: "Portuguese (Portugal)", nativeName: "Português (Portugal)", flag: "🇵🇹"),
            Language(code: "pt-AO", name: "Portuguese (Angola)", nativeName: "Português (Angola)", flag: "🇦🇴", regionalVariant: "AO"),
            Language(code: "pt-BR", name: "Portuguese (Brazil)", nativeName: "Português (Brasil)", flag: "🇧🇷", regionalVariant: "BR"),
            Language(code: "pa", name: "Punjabi", nativeName: "ਪੰਜਾਬੀ", flag: "🇮🇳"),
            Language(code: "ro", name: "Romanian", nativeName: "Română", flag: "🇷🇴"),
            Language(code: "ru", name: "Russian", nativeName: "Русский", flag: "🇷🇺"),
            Language(code: "sr", name: "Serbian", nativeName: "Српски", flag: "🇷🇸"),
            Language(code: "sk", name: "Slovak", nativeName: "Slovenčina", flag: "🇸🇰"),
            Language(code: "sl", name: "Slovenian", nativeName: "Slovenščina", flag: "🇸🇮"),
            Language(code: "es", name: "Spanish", nativeName: "Español", flag: "🇪🇸"),
            Language(code: "es-AR", name: "Spanish (Argentina)", nativeName: "Español (Argentina)", flag: "🇦🇷", regionalVariant: "AR"),
            Language(code: "es-CL", name: "Spanish (Chile)", nativeName: "Español (Chile)", flag: "🇨🇱", regionalVariant: "CL"),
            Language(code: "es-CO", name: "Spanish (Colombia)", nativeName: "Español (Colombia)", flag: "🇨🇴", regionalVariant: "CO"),
            Language(code: "es-CU", name: "Spanish (Cuba)", nativeName: "Español (Cuba)", flag: "🇨🇺", regionalVariant: "CU"),
            Language(code: "es-DO", name: "Spanish (Dominican Republic)", nativeName: "Español (República Dominicana)", flag: "🇩🇴", regionalVariant: "DO"),
            Language(code: "es-MX", name: "Spanish (Mexico)", nativeName: "Español (México)", flag: "🇲🇽", regionalVariant: "MX"),
            Language(code: "es-PR", name: "Spanish (Puerto Rico)", nativeName: "Español (Puerto Rico)", flag: "🇵🇷", regionalVariant: "PR"),
            Language(code: "sw", name: "Swahili", nativeName: "Kiswahili", flag: "🇰🇪"),
            Language(code: "sv", name: "Swedish", nativeName: "Svenska", flag: "🇸🇪"),
            Language(code: "ta", name: "Tamil", nativeName: "தமிழ்", flag: "🇮🇳"),
            Language(code: "te", name: "Telugu", nativeName: "తెలుగు", flag: "🇮🇳"),
            Language(code: "th", name: "Thai", nativeName: "ไทย", flag: "🇹🇭"),
            Language(code: "tr", name: "Turkish", nativeName: "Türkçe", flag: "🇹🇷"),
            Language(code: "uk", name: "Ukrainian", nativeName: "Українська", flag: "🇺🇦"),
            Language(code: "ur", name: "Urdu", nativeName: "اردو", flag: "🇵🇰"),
            Language(code: "uz", name: "Uzbek", nativeName: "Oʻzbekcha", flag: "🇺🇿"),
            Language(code: "vi", name: "Vietnamese", nativeName: "Tiếng Việt", flag: "🇻🇳"),
            Language(code: "cy", name: "Welsh", nativeName: "Cymraeg", flag: "🏴󠁧󠁢󠁷󠁬󠁳󠁿"),
        ]
        return [.auto] + catalogue
    }()

    /// Resolves a code, an English name or a native name — history rows saved by
    /// older builds stored whichever was current at the time.
    static func named(_ label: String) -> Language? {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let exact = all.first(where: { $0.code == trimmed || $0.name == trimmed || $0.nativeName == trimmed }) {
            return exact
        }
        // "English (US)" was the label before names were spelled out.
        if let loose = all.first(where: {
            $0.name.localizedCaseInsensitiveContains(trimmed) || $0.nativeName.localizedCaseInsensitiveContains(trimmed)
        }) {
            return loose
        }
        return Language(code: trimmed, name: trimmed, nativeName: "", flag: "")
    }
}
