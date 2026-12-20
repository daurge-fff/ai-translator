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
    ///
    /// Anything not listed below falls back to the code itself. That is often
    /// not a locale the voice catalogue knows, but a failed lookup makes the
    /// system stay quiet while an English fallback would confidently read
    /// Tigrinya with an American accent.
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
        // Languages added with the wider catalogue: the obvious country for a
        // system voice, where one exists.
        case "hy": return "hy-AM"
        case "az": return "az-AZ"
        case "be": return "be-BY"
        case "ka": return "ka-GE"
        case "kk": return "kk-KZ"
        case "ky": return "ky-KG"
        case "mn": return "mn-MN"
        case "my": return "my-MM"
        case "km": return "km-KH"
        case "lo": return "lo-LA"
        case "ne": return "ne-NP"
        case "si": return "si-LK"
        case "as": return "as-IN"
        case "or": return "or-IN"
        case "sd": return "sd-PK"
        case "ps": return "ps-AF"
        case "ku": return "ku-TR"
        case "ug": return "ug-CN"
        case "bo": return "bo-CN"
        case "dz": return "dz-BT"
        case "ti": return "ti-ET"
        case "om": return "om-ET"
        case "so": return "so-SO"
        case "ha": return "ha-NG"
        case "ig": return "ig-NG"
        case "yo": return "yo-NG"
        case "zu": return "zu-ZA"
        case "xh": return "xh-ZA"
        case "st": return "st-ZA"
        case "tn": return "tn-ZA"
        case "ts": return "ts-ZA"
        case "ss": return "ss-ZA"
        case "ve": return "ve-ZA"
        case "nr": return "nr-ZA"
        case "nso": return "nso-ZA"
        case "rw": return "rw-RW"
        case "rn": return "rn-BI"
        case "lg": return "lg-UG"
        case "ny": return "ny-MW"
        case "sn": return "sn-ZW"
        case "mg": return "mg-MG"
        case "gd": return "gd-GB"
        case "br": return "br-FR"
        case "oc": return "oc-FR"
        case "co": return "co-FR"
        case "fy": return "fy-NL"
        case "li": return "li-NL"
        case "wa": return "wa-BE"
        case "rm": return "rm-CH"
        case "fo": return "fo-FO"
        case "kl": return "kl-GL"
        case "se": return "se-NO"
        case "jv": return "jv-ID"
        case "su": return "su-ID"
        case "ceb": return "ceb-PH"
        case "ilo": return "ilo-PH"
        case "haw": return "haw-US"
        case "mi": return "mi-NZ"
        case "sm": return "sm-WS"
        case "to": return "to-TO"
        case "fj": return "fj-FJ"
        case "ty": return "ty-PF"
        case "mh": return "mh-MH"
        case "gn": return "gn-PY"
        case "qu": return "qu-PE"
        case "ay": return "ay-BO"
        case "ht": return "ht-HT"
        case "tg": return "tg-TJ"
        case "tk": return "tk-TM"
        case "tt": return "tt-RU"
        case "ba": return "ba-RU"
        case "cv": return "cv-RU"
        case "ce": return "ce-RU"
        case "os": return "os-RU"
        case "kv": return "kv-RU"
        case "ab": return "ab-GE"
        case "av": return "av-RU"
        case "uz": return "uz-UZ"
        // Everything else — constructed languages, liturgical languages and
        // codes the voice catalogue has never heard of — stays on its own code.
        default: return code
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

    /// Auto-detect first, then every language in English alphabetical order.
    /// Regional variants sit directly under their language, never scattered
    /// through the alphabet: the canonical variant first (`en-US` before
    /// `en-AU`, `pt-PT` before `pt-BR`), then the remaining regions.
    ///
    /// There is no "first language" for a reason: a list that starts with Russian
    /// tells a French user that the app was not built for them, and the same is
    /// true of any other order that puts one language above the rest.
    ///
    /// The catalogue is deliberately close to "every language a person could
    /// want": all of ISO 639-1 plus the regional and script variants the backend
    /// and the system voices actually distinguish. Codes are what the API
    /// receives, so they must never be renamed — history rows store them.
    static let all: [Language] = {
        let catalogue: [Language] = [
            Language(code: "ab", name: "Abkhaz", nativeName: "Аҧсуа", flag: "🇬🇪"),
            Language(code: "ace", name: "Acehnese", nativeName: "Bahsa Acèh", flag: "🇮🇩"),
            Language(code: "aa", name: "Afar", nativeName: "Qafar af", flag: "🇪🇹"),
            Language(code: "af", name: "Afrikaans", nativeName: "Afrikaans", flag: "🇿🇦"),
            Language(code: "ak", name: "Akan (Twi)", nativeName: "Akan", flag: "🇬🇭"),
            Language(code: "sq", name: "Albanian", nativeName: "Shqip", flag: "🇦🇱"),
            Language(code: "am", name: "Amharic", nativeName: "አማርኛ", flag: "🇪🇹"),
            Language(code: "ar", name: "Arabic", nativeName: "العربية", flag: "🇸🇦"),
            Language(code: "ar-AE", name: "Arabic (United Arab Emirates)", nativeName: "العربية (الإمارات)", flag: "🇦🇪", regionalVariant: "AE"),
            Language(code: "ar-EG", name: "Arabic (Egypt)", nativeName: "العربية (مصر)", flag: "🇪🇬", regionalVariant: "EG"),
            Language(code: "an", name: "Aragonese", nativeName: "Aragonés", flag: "🇪🇸"),
            Language(code: "hy", name: "Armenian", nativeName: "Հայերեն", flag: "🇦🇲"),
            Language(code: "as", name: "Assamese", nativeName: "অসমীয়া", flag: "🇮🇳"),
            Language(code: "av", name: "Avar", nativeName: "Авар мацӀ", flag: "🇷🇺"),
            Language(code: "ay", name: "Aymara", nativeName: "Aymar aru", flag: "🇧🇴"),
            Language(code: "az", name: "Azerbaijani", nativeName: "Azərbaycanca", flag: "🇦🇿"),
            Language(code: "bm", name: "Bambara", nativeName: "Bamanankan", flag: "🇲🇱"),
            Language(code: "ba", name: "Bashkir", nativeName: "Башҡортса", flag: "🇷🇺"),
            Language(code: "eu", name: "Basque", nativeName: "Euskara", flag: "🇪🇸"),
            Language(code: "be", name: "Belarusian", nativeName: "Беларуская", flag: "🇧🇾"),
            Language(code: "bn", name: "Bengali", nativeName: "বাংলা", flag: "🇧🇩"),
            Language(code: "bho", name: "Bhojpuri", nativeName: "भोजपुरी", flag: "🇮🇳"),
            Language(code: "bi", name: "Bislama", nativeName: "Bislama", flag: "🇻🇺"),
            Language(code: "bs", name: "Bosnian", nativeName: "Bosanski", flag: "🇧🇦"),
            Language(code: "br", name: "Breton", nativeName: "Brezhoneg", flag: "🇫🇷"),
            Language(code: "bg", name: "Bulgarian", nativeName: "Български", flag: "🇧🇬"),
            Language(code: "my", name: "Burmese", nativeName: "မြန်မာဘာသာ", flag: "🇲🇲"),
            Language(code: "yue", name: "Cantonese", nativeName: "廣東話", flag: "🇭🇰"),
            Language(code: "ca", name: "Catalan", nativeName: "Català", flag: "🇪🇸"),
            Language(code: "ceb", name: "Cebuano", nativeName: "Cebuano", flag: "🇵🇭"),
            Language(code: "ch", name: "Chamorro", nativeName: "Chamoru", flag: "🇬🇺"),
            Language(code: "ce", name: "Chechen", nativeName: "Нохчийн", flag: "🇷🇺"),
            Language(code: "ny", name: "Chichewa", nativeName: "Chichewa", flag: "🇲🇼"),
            Language(code: "zh-CN", name: "Chinese (Simplified)", nativeName: "简体中文", flag: "🇨🇳"),
            Language(code: "zh-HK", name: "Chinese (Hong Kong)", nativeName: "繁體中文（香港）", flag: "🇭🇰", regionalVariant: "HK"),
            Language(code: "zh-TW", name: "Chinese (Traditional)", nativeName: "繁體中文", flag: "🇹🇼"),
            Language(code: "cu", name: "Church Slavonic", nativeName: "Словѣньскъ", flag: ""),
            Language(code: "cv", name: "Chuvash", nativeName: "Чӑвашла", flag: "🇷🇺"),
            Language(code: "kw", name: "Cornish", nativeName: "Kernewek", flag: "🇬🇧"),
            Language(code: "co", name: "Corsican", nativeName: "Corsu", flag: "🇫🇷"),
            Language(code: "cr", name: "Cree", nativeName: "ᓀᐦᐃᔭᐍᐏᐣ", flag: "🇨🇦"),
            Language(code: "hr", name: "Croatian", nativeName: "Hrvatski", flag: "🇭🇷"),
            Language(code: "cs", name: "Czech", nativeName: "Čeština", flag: "🇨🇿"),
            Language(code: "da", name: "Danish", nativeName: "Dansk", flag: "🇩🇰"),
            Language(code: "dv", name: "Dhivehi", nativeName: "ދިވެހި", flag: "🇲🇻"),
            Language(code: "doi", name: "Dogri", nativeName: "डोगरी", flag: "🇮🇳"),
            Language(code: "nl", name: "Dutch", nativeName: "Nederlands", flag: "🇳🇱"),
            Language(code: "dz", name: "Dzongkha", nativeName: "རྫོང་ཁ", flag: "🇧🇹"),
            Language(code: "en-US", name: "English (United States)", nativeName: "English (US)", flag: "🇺🇸", regionalVariant: "US"),
            Language(code: "en-AU", name: "English (Australia)", nativeName: "English (AU)", flag: "🇦🇺", regionalVariant: "AU"),
            Language(code: "en-CA", name: "English (Canada)", nativeName: "English (CA)", flag: "🇨🇦", regionalVariant: "CA"),
            Language(code: "en-IN", name: "English (India)", nativeName: "English (IN)", flag: "🇮🇳", regionalVariant: "IN"),
            Language(code: "en-PH", name: "English (Philippines)", nativeName: "English (PH)", flag: "🇵🇭", regionalVariant: "PH"),
            Language(code: "en-UK", name: "English (United Kingdom)", nativeName: "English (UK)", flag: "🇬🇧", regionalVariant: "UK"),
            Language(code: "eo", name: "Esperanto", nativeName: "Esperanto", flag: ""),
            Language(code: "et", name: "Estonian", nativeName: "Eesti", flag: "🇪🇪"),
            Language(code: "ee", name: "Ewe", nativeName: "Eʋegbe", flag: "🇬🇭"),
            Language(code: "fo", name: "Faroese", nativeName: "Føroyskt", flag: "🇫🇴"),
            Language(code: "fj", name: "Fijian", nativeName: "Na Vosa Vakaviti", flag: "🇫🇯"),
            Language(code: "fil", name: "Filipino", nativeName: "Filipino", flag: "🇵🇭"),
            Language(code: "fi", name: "Finnish", nativeName: "Suomi", flag: "🇫🇮"),
            Language(code: "fr", name: "French", nativeName: "Français", flag: "🇫🇷"),
            Language(code: "fr-BE", name: "French (Belgium)", nativeName: "Français (Belgique)", flag: "🇧🇪", regionalVariant: "BE"),
            Language(code: "fr-CA", name: "French (Canada)", nativeName: "Français (Canada)", flag: "🇨🇦", regionalVariant: "CA"),
            Language(code: "fr-CH", name: "French (Switzerland)", nativeName: "Français (Suisse)", flag: "🇨🇭", regionalVariant: "CH"),
            Language(code: "fy", name: "Frisian", nativeName: "Frysk", flag: "🇳🇱"),
            Language(code: "ff", name: "Fula", nativeName: "Fulfulde", flag: "🇸🇳"),
            Language(code: "gl", name: "Galician", nativeName: "Galego", flag: "🇪🇸"),
            Language(code: "ka", name: "Georgian", nativeName: "ქართული", flag: "🇬🇪"),
            Language(code: "de", name: "German", nativeName: "Deutsch", flag: "🇩🇪"),
            Language(code: "de-AT", name: "German (Austria)", nativeName: "Deutsch (Österreich)", flag: "🇦🇹", regionalVariant: "AT"),
            Language(code: "de-CH", name: "German (Switzerland)", nativeName: "Deutsch (Schweiz)", flag: "🇨🇭", regionalVariant: "CH"),
            Language(code: "el", name: "Greek", nativeName: "Ελληνικά", flag: "🇬🇷"),
            Language(code: "gn", name: "Guarani", nativeName: "Avañe'ẽ", flag: "🇵🇾"),
            Language(code: "gu", name: "Gujarati", nativeName: "ગુજરાતી", flag: "🇮🇳"),
            Language(code: "ht", name: "Haitian Creole", nativeName: "Kreyòl ayisyen", flag: "🇭🇹"),
            Language(code: "ha", name: "Hausa", nativeName: "Hausa", flag: "🇳🇬"),
            Language(code: "haw", name: "Hawaiian", nativeName: "ʻŌlelo Hawaiʻi", flag: "🇺🇸"),
            Language(code: "he", name: "Hebrew", nativeName: "עברית", flag: "🇮🇱"),
            Language(code: "hz", name: "Herero", nativeName: "Otjiherero", flag: "🇳🇦"),
            Language(code: "hi", name: "Hindi", nativeName: "हिन्दी", flag: "🇮🇳"),
            Language(code: "hi-Latn", name: "Hindi (Latin script)", nativeName: "Hindi (Latin)", flag: "🇮🇳", regionalVariant: "Latn"),
            Language(code: "ho", name: "Hiri Motu", nativeName: "Hiri Motu", flag: "🇵🇬"),
            Language(code: "hmn", name: "Hmong", nativeName: "Hmoob", flag: "🇱🇦"),
            Language(code: "hu", name: "Hungarian", nativeName: "Magyar", flag: "🇭🇺"),
            Language(code: "is", name: "Icelandic", nativeName: "Íslenska", flag: "🇮🇸"),
            Language(code: "io", name: "Ido", nativeName: "Ido", flag: ""),
            Language(code: "ig", name: "Igbo", nativeName: "Igbo", flag: "🇳🇬"),
            Language(code: "ilo", name: "Ilocano", nativeName: "Ilokano", flag: "🇵🇭"),
            Language(code: "id", name: "Indonesian", nativeName: "Bahasa Indonesia", flag: "🇮🇩"),
            Language(code: "ia", name: "Interlingua", nativeName: "Interlingua", flag: ""),
            Language(code: "ie", name: "Interlingue", nativeName: "Interlingue", flag: ""),
            Language(code: "iu", name: "Inuktitut", nativeName: "ᐃᓄᒃᑎᑐᑦ", flag: "🇨🇦"),
            Language(code: "ik", name: "Inupiaq", nativeName: "Iñupiaq", flag: "🇺🇸"),
            Language(code: "ga", name: "Irish", nativeName: "Gaeilge", flag: "🇮🇪"),
            Language(code: "it", name: "Italian", nativeName: "Italiano", flag: "🇮🇹"),
            Language(code: "ja", name: "Japanese", nativeName: "日本語", flag: "🇯🇵"),
            Language(code: "jv", name: "Javanese", nativeName: "Basa Jawa", flag: "🇮🇩"),
            Language(code: "kl", name: "Kalaallisut", nativeName: "Kalaallisut", flag: "🇬🇱"),
            Language(code: "kn", name: "Kannada", nativeName: "ಕನ್ನಡ", flag: "🇮🇳"),
            Language(code: "kr", name: "Kanuri", nativeName: "Kanuri", flag: "🇳🇬"),
            Language(code: "ks", name: "Kashmiri", nativeName: "کٲشُر", flag: "🇮🇳"),
            Language(code: "kk", name: "Kazakh", nativeName: "Қазақша", flag: "🇰🇿"),
            Language(code: "km", name: "Khmer", nativeName: "ខ្មែរ", flag: "🇰🇭"),
            Language(code: "ki", name: "Kikuyu", nativeName: "Gĩkũyũ", flag: "🇰🇪"),
            Language(code: "rw", name: "Kinyarwanda", nativeName: "Ikinyarwanda", flag: "🇷🇼"),
            Language(code: "rn", name: "Kirundi", nativeName: "Ikirundi", flag: "🇧🇮"),
            Language(code: "kv", name: "Komi", nativeName: "Коми кыв", flag: "🇷🇺"),
            Language(code: "kg", name: "Kongo", nativeName: "Kikongo", flag: "🇨🇩"),
            Language(code: "gom", name: "Konkani", nativeName: "कोंकणी", flag: "🇮🇳"),
            Language(code: "ko", name: "Korean", nativeName: "한국어", flag: "🇰🇷"),
            Language(code: "kri", name: "Krio", nativeName: "Krio", flag: "🇸🇱"),
            Language(code: "kj", name: "Kuanyama", nativeName: "Oshikwanyama", flag: "🇳🇦"),
            Language(code: "ku", name: "Kurdish (Kurmanji)", nativeName: "Kurdî", flag: "🇹🇷"),
            Language(code: "ckb", name: "Kurdish (Sorani)", nativeName: "سۆرانی", flag: "🇮🇶"),
            Language(code: "ky", name: "Kyrgyz", nativeName: "Кыргызча", flag: "🇰🇬"),
            Language(code: "lo", name: "Lao", nativeName: "ລາວ", flag: "🇱🇦"),
            Language(code: "la", name: "Latin", nativeName: "Latina", flag: "🇻🇦"),
            Language(code: "lv", name: "Latvian", nativeName: "Latviešu", flag: "🇱🇻"),
            Language(code: "li", name: "Limburgish", nativeName: "Limburgs", flag: "🇳🇱"),
            Language(code: "ln", name: "Lingala", nativeName: "Lingála", flag: "🇨🇩"),
            Language(code: "lt", name: "Lithuanian", nativeName: "Lietuvių", flag: "🇱🇹"),
            Language(code: "lu", name: "Luba-Katanga", nativeName: "Kiluba", flag: "🇨🇩"),
            Language(code: "lg", name: "Luganda", nativeName: "Luganda", flag: "🇺🇬"),
            Language(code: "lb", name: "Luxembourgish", nativeName: "Lëtzebuergesch", flag: "🇱🇺"),
            Language(code: "mk", name: "Macedonian", nativeName: "Македонски", flag: "🇲🇰"),
            Language(code: "mai", name: "Maithili", nativeName: "मैथिली", flag: "🇮🇳"),
            Language(code: "mg", name: "Malagasy", nativeName: "Malagasy", flag: "🇲🇬"),
            Language(code: "ms", name: "Malay", nativeName: "Bahasa Melayu", flag: "🇲🇾"),
            Language(code: "ml", name: "Malayalam", nativeName: "മലയാളം", flag: "🇮🇳"),
            Language(code: "mt", name: "Maltese", nativeName: "Malti", flag: "🇲🇹"),
            Language(code: "gv", name: "Manx", nativeName: "Gaelg", flag: "🇮🇲"),
            Language(code: "mi", name: "Maori", nativeName: "Te Reo Māori", flag: "🇳🇿"),
            Language(code: "mr", name: "Marathi", nativeName: "मराठी", flag: "🇮🇳"),
            Language(code: "mh", name: "Marshallese", nativeName: "Kajin M̧ajeļ", flag: "🇲🇭"),
            Language(code: "mni", name: "Meiteilon (Manipuri)", nativeName: "মৈতৈলোন্", flag: "🇮🇳"),
            Language(code: "lus", name: "Mizo", nativeName: "Mizo ṭawng", flag: "🇮🇳"),
            Language(code: "mn", name: "Mongolian", nativeName: "Монгол", flag: "🇲🇳"),
            Language(code: "na", name: "Nauru", nativeName: "Dorerin Naoero", flag: "🇳🇷"),
            Language(code: "nv", name: "Navajo", nativeName: "Diné bizaad", flag: "🇺🇸"),
            Language(code: "ng", name: "Ndonga", nativeName: "Oshindonga", flag: "🇳🇦"),
            Language(code: "ne", name: "Nepali", nativeName: "नेपाली", flag: "🇳🇵"),
            Language(code: "nd", name: "North Ndebele", nativeName: "isiNdebele", flag: "🇿🇼"),
            Language(code: "se", name: "Northern Sami", nativeName: "Davvisámegiella", flag: "🇳🇴"),
            Language(code: "no", name: "Norwegian", nativeName: "Norsk", flag: "🇳🇴"),
            Language(code: "oc", name: "Occitan", nativeName: "Occitan", flag: "🇫🇷"),
            Language(code: "or", name: "Odia (Oriya)", nativeName: "ଓଡ଼ିଆ", flag: "🇮🇳"),
            Language(code: "oj", name: "Ojibwe", nativeName: "Anishinaabemowin", flag: "🇨🇦"),
            Language(code: "om", name: "Oromo", nativeName: "Afaan Oromoo", flag: "🇪🇹"),
            Language(code: "os", name: "Ossetian", nativeName: "Ирон", flag: "🇷🇺"),
            Language(code: "pi", name: "Pali", nativeName: "पालि", flag: ""),
            Language(code: "ps", name: "Pashto", nativeName: "پښتو", flag: "🇦🇫"),
            Language(code: "fa", name: "Persian", nativeName: "فارسی", flag: "🇮🇷"),
            Language(code: "pl", name: "Polish", nativeName: "Polski", flag: "🇵🇱"),
            Language(code: "pt-PT", name: "Portuguese (Portugal)", nativeName: "Português (Portugal)", flag: "🇵🇹"),
            Language(code: "pt-AO", name: "Portuguese (Angola)", nativeName: "Português (Angola)", flag: "🇦🇴", regionalVariant: "AO"),
            Language(code: "pt-BR", name: "Portuguese (Brazil)", nativeName: "Português (Brasil)", flag: "🇧🇷", regionalVariant: "BR"),
            Language(code: "pa", name: "Punjabi", nativeName: "ਪੰਜਾਬੀ", flag: "🇮🇳"),
            Language(code: "qu", name: "Quechua", nativeName: "Runasimi", flag: "🇵🇪"),
            Language(code: "ro", name: "Romanian", nativeName: "Română", flag: "🇷🇴"),
            Language(code: "rm", name: "Romansh", nativeName: "Rumantsch", flag: "🇨🇭"),
            Language(code: "ru", name: "Russian", nativeName: "Русский", flag: "🇷🇺"),
            Language(code: "sm", name: "Samoan", nativeName: "Gagana Sāmoa", flag: "🇼🇸"),
            Language(code: "sg", name: "Sango", nativeName: "Sängö", flag: "🇨🇫"),
            Language(code: "sa", name: "Sanskrit", nativeName: "संस्कृतम्", flag: "🇮🇳"),
            Language(code: "sc", name: "Sardinian", nativeName: "Sardu", flag: "🇮🇹"),
            Language(code: "gd", name: "Scottish Gaelic", nativeName: "Gàidhlig", flag: "🏴󠁧󠁢󠁳󠁣󠁴󠁿"),
            Language(code: "nso", name: "Sepedi", nativeName: "Sepedi", flag: "🇿🇦"),
            Language(code: "sr", name: "Serbian", nativeName: "Српски", flag: "🇷🇸"),
            Language(code: "sn", name: "Shona", nativeName: "chiShona", flag: "🇿🇼"),
            Language(code: "ii", name: "Sichuan Yi", nativeName: "ꆈꌠꉙ", flag: "🇨🇳"),
            Language(code: "sd", name: "Sindhi", nativeName: "سنڌي", flag: "🇵🇰"),
            Language(code: "si", name: "Sinhala", nativeName: "සිංහල", flag: "🇱🇰"),
            Language(code: "sk", name: "Slovak", nativeName: "Slovenčina", flag: "🇸🇰"),
            Language(code: "sl", name: "Slovenian", nativeName: "Slovenščina", flag: "🇸🇮"),
            Language(code: "so", name: "Somali", nativeName: "Soomaali", flag: "🇸🇴"),
            Language(code: "nr", name: "South Ndebele", nativeName: "isiNdebele", flag: "🇿🇦"),
            Language(code: "st", name: "Southern Sotho", nativeName: "Sesotho", flag: "🇱🇸"),
            Language(code: "es", name: "Spanish", nativeName: "Español", flag: "🇪🇸"),
            Language(code: "es-AR", name: "Spanish (Argentina)", nativeName: "Español (Argentina)", flag: "🇦🇷", regionalVariant: "AR"),
            Language(code: "es-CL", name: "Spanish (Chile)", nativeName: "Español (Chile)", flag: "🇨🇱", regionalVariant: "CL"),
            Language(code: "es-CO", name: "Spanish (Colombia)", nativeName: "Español (Colombia)", flag: "🇨🇴", regionalVariant: "CO"),
            Language(code: "es-CU", name: "Spanish (Cuba)", nativeName: "Español (Cuba)", flag: "🇨🇺", regionalVariant: "CU"),
            Language(code: "es-DO", name: "Spanish (Dominican Republic)", nativeName: "Español (República Dominicana)", flag: "🇩🇴", regionalVariant: "DO"),
            Language(code: "es-MX", name: "Spanish (Mexico)", nativeName: "Español (México)", flag: "🇲🇽", regionalVariant: "MX"),
            Language(code: "es-PR", name: "Spanish (Puerto Rico)", nativeName: "Español (Puerto Rico)", flag: "🇵🇷", regionalVariant: "PR"),
            Language(code: "su", name: "Sundanese", nativeName: "Basa Sunda", flag: "🇮🇩"),
            Language(code: "sw", name: "Swahili", nativeName: "Kiswahili", flag: "🇰🇪"),
            Language(code: "ss", name: "Swati", nativeName: "SiSwati", flag: "🇸🇿"),
            Language(code: "sv", name: "Swedish", nativeName: "Svenska", flag: "🇸🇪"),
            Language(code: "ty", name: "Tahitian", nativeName: "Reo Tahiti", flag: "🇵🇫"),
            Language(code: "tg", name: "Tajik", nativeName: "Тоҷикӣ", flag: "🇹🇯"),
            Language(code: "ta", name: "Tamil", nativeName: "தமிழ்", flag: "🇮🇳"),
            Language(code: "tt", name: "Tatar", nativeName: "Татарча", flag: "🇷🇺"),
            Language(code: "te", name: "Telugu", nativeName: "తెలుగు", flag: "🇮🇳"),
            Language(code: "th", name: "Thai", nativeName: "ไทย", flag: "🇹🇭"),
            Language(code: "bo", name: "Tibetan", nativeName: "བོད་སྐད་", flag: "🇨🇳"),
            Language(code: "ti", name: "Tigrinya", nativeName: "ትግርኛ", flag: "🇪🇷"),
            Language(code: "to", name: "Tongan", nativeName: "Lea faka-Tonga", flag: "🇹🇴"),
            Language(code: "ts", name: "Tsonga", nativeName: "Xitsonga", flag: "🇿🇦"),
            Language(code: "tn", name: "Tswana", nativeName: "Setswana", flag: "🇧🇼"),
            Language(code: "tr", name: "Turkish", nativeName: "Türkçe", flag: "🇹🇷"),
            Language(code: "tk", name: "Turkmen", nativeName: "Türkmençe", flag: "🇹🇲"),
            Language(code: "uk", name: "Ukrainian", nativeName: "Українська", flag: "🇺🇦"),
            Language(code: "ur", name: "Urdu", nativeName: "اردو", flag: "🇵🇰"),
            Language(code: "ug", name: "Uyghur", nativeName: "ئۇيغۇرچە", flag: "🇨🇳"),
            Language(code: "uz", name: "Uzbek", nativeName: "Oʻzbekcha", flag: "🇺🇿"),
            Language(code: "ve", name: "Venda", nativeName: "Tshivenda", flag: "🇿🇦"),
            Language(code: "vi", name: "Vietnamese", nativeName: "Tiếng Việt", flag: "🇻🇳"),
            Language(code: "vo", name: "Volapük", nativeName: "Volapük", flag: ""),
            Language(code: "wa", name: "Walloon", nativeName: "Walon", flag: "🇧🇪"),
            Language(code: "cy", name: "Welsh", nativeName: "Cymraeg", flag: "🏴󠁧󠁢󠁷󠁬󠁳󠁿"),
            Language(code: "wo", name: "Wolof", nativeName: "Wolof", flag: "🇸🇳"),
            Language(code: "xh", name: "Xhosa", nativeName: "isiXhosa", flag: "🇿🇦"),
            Language(code: "yi", name: "Yiddish", nativeName: "ייִדיש", flag: "🇮🇱"),
            Language(code: "yo", name: "Yoruba", nativeName: "Yorùbá", flag: "🇳🇬"),
            Language(code: "za", name: "Zhuang", nativeName: "Vahcuengh", flag: "🇨🇳"),
            Language(code: "zu", name: "Zulu", nativeName: "isiZulu", flag: "🇿🇦"),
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
