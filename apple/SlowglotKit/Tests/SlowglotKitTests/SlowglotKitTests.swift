import XCTest
import SwiftData
@testable import SlowglotKit

/// Contract-level tests for SlowglotKit. They run without a network: the API
/// client is exercised against a stubbed `URLProtocol`, and the store against an
/// in-memory container.
final class SlowglotKitTests: XCTestCase {

    // MARK: Languages

    func testLanguagesAreUniqueAndContainThePair() {
        let codes = Language.all.map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count, "language codes must be unique")
        XCTAssertFalse(Language.all.contains { $0.code.isEmpty })
        XCTAssertNotNil(Language.named("en-US"))
        XCTAssertEqual(Language.named("ru")?.name, "Russian")
    }

    func testLanguageLookupAcceptsEverySpellingOlderBuildsWrote() {
        XCTAssertEqual(Language.named("en-US")?.code, "en-US")
        XCTAssertEqual(Language.named("English (United States)")?.code, "en-US")
        XCTAssertEqual(Language.named("English (US)")?.code, "en-US")
        XCTAssertEqual(Language.named("Русский")?.code, "ru")
        // An unknown label is preserved rather than dropped.
        XCTAssertEqual(Language.named("Klingon")?.code, "Klingon")
    }

    func testSearchMatchesBothNamesAndCode() {
        let german = Language.named("de")!
        XCTAssertTrue(german.matches("deutsch"))
        XCTAssertTrue(german.matches("germ"))
        XCTAssertTrue(german.matches("de"))
        XCTAssertFalse(german.matches("french"))
        XCTAssertTrue(german.matches("  "), "an empty query matches everything")
    }

    func testTheCanonicalVariantComesFirstAndDropsItsRegion() {
        let codes = Language.all.map(\.code)

        // Portugal and the United States are the reference variants: they lead
        // their group and their label is just the language, because the flag
        // already names the country.
        XCTAssertLessThan(codes.firstIndex(of: "pt-PT")!, codes.firstIndex(of: "pt-AO")!)
        XCTAssertLessThan(codes.firstIndex(of: "pt-PT")!, codes.firstIndex(of: "pt-BR")!)
        XCTAssertLessThan(codes.firstIndex(of: "en-US")!, codes.firstIndex(of: "en-AU")!)

        XCTAssertEqual(Language.named("pt-PT")?.displayName, "Portuguese")
        XCTAssertEqual(Language.named("pt-PT")?.shortName, "Português")
        XCTAssertEqual(Language.named("pt-BR")?.displayName, "Portuguese (Brazil)")
        XCTAssertEqual(Language.named("en-US")?.displayName, "English")
        XCTAssertEqual(Language.named("en-UK")?.displayName, "English (United Kingdom)")
    }

    func testCatalogueCoversNearlyEveryLanguage() {
        let catalogue = Language.all.filter { !$0.isAuto }
        XCTAssertGreaterThanOrEqual(catalogue.count, 190, "the picker must not look like a shortlist")
        XCTAssertLessThanOrEqual(catalogue.count, 220, "past a few hundred the picker stops being browsable")

        XCTAssertEqual(Set(catalogue.map(\.code)).count, catalogue.count, "language codes must be unique")
        for language in catalogue {
            XCTAssertFalse(language.code.isEmpty)
            XCTAssertFalse(language.name.isEmpty, "\(language.code) needs an English name")
            XCTAssertFalse(language.nativeName.isEmpty, "\(language.name) needs a native name")
        }

        // Languages added with the wide catalogue: history rows and older
        // builds stored any of the three labels, so all three must resolve.
        // `nd` and `nr` are left out on purpose — they share a native name.
        let added = ["ace", "ak", "as", "av", "ay", "ba", "bho", "br", "my", "ceb",
                     "ny", "co", "dv", "doi", "eo", "ee", "fy", "gn", "ht", "ha",
                     "haw", "hmn", "ig", "ilo", "jv", "rw", "gom", "kri", "ckb",
                     "ky", "lo", "la", "ln", "lg", "mai", "mg", "mi", "mni", "lus",
                     "ne", "or", "om", "qu", "sm", "sa", "gd", "nso", "st", "sn",
                     "sd", "si", "so", "su", "tg", "tt", "ti", "ts", "tk", "ug",
                     "xh", "yi", "yo", "zu"]
        for code in added {
            guard let language = Language.named(code) else {
                XCTFail("\(code) is missing from the catalogue")
                continue
            }
            XCTAssertEqual(language.code, code)
            XCTAssertEqual(Language.named(language.name)?.code, code, "\(language.name) must resolve")
            XCTAssertEqual(Language.named(language.nativeName)?.code, code, "\(language.nativeName) must resolve")
        }
    }

    func testVariantsSitUnderTheirLanguageAndTheCanonicalOneLeads() {
        let codes = Language.all.map(\.code)
        func index(_ code: String) -> Int {
            guard let position = codes.firstIndex(of: code) else {
                XCTFail("\(code) is missing from the catalogue")
                return 0
            }
            return position
        }

        let groups: [(canonical: String, variants: [String])] = [
            ("en-US", ["en-AU", "en-CA", "en-IN", "en-PH", "en-UK"]),
            ("pt-PT", ["pt-AO", "pt-BR"]),
            ("ar", ["ar-AE", "ar-EG"]),
            ("zh-CN", ["zh-HK", "zh-TW"]),
            ("fr", ["fr-BE", "fr-CA", "fr-CH"]),
            ("de", ["de-AT", "de-CH"]),
            ("es", ["es-AR", "es-CL", "es-CO", "es-CU", "es-DO", "es-MX", "es-PR"]),
            ("hi", ["hi-Latn"]),
        ]

        for group in groups {
            let positions = ([group.canonical] + group.variants).map(index)
            let contiguous = Array(positions[0]...(positions[0] + positions.count - 1))
            XCTAssertEqual(positions, contiguous, "\(group.canonical) and its variants must sit together, canonical first")
        }

        // Fold the variants into their base name: what is left must read as one
        // alphabetical list, so the picker never needs a second index.
        let baseNames = Language.all
            .filter { !$0.isAuto }
            .map { $0.name.components(separatedBy: " (").first ?? $0.name }
        var seen = Set<String>()
        let firstAppearances = baseNames.filter { seen.insert($0).inserted }
        XCTAssertEqual(firstAppearances, firstAppearances.sorted(), "languages must be sorted by English name")
    }

    func testUnknownLanguageDoesNotGetAnEnglishVoice() {
        let unsupported = Language(code: "tlh", name: "Klingon", nativeName: "tlhIngan Hol", flag: "")
        XCTAssertEqual(unsupported.speechLocale, "tlh")
        XCTAssertNotEqual(unsupported.speechLocale, "en-US")

        // Catalogue languages without a voice mapping keep their own code too.
        XCTAssertEqual(Language.named("vo")?.speechLocale, "vo")
        XCTAssertEqual(Language.named("eo")?.speechLocale, "eo")

        // The mappings that existed before the catalogue grew still hold.
        XCTAssertEqual(Language.named("ru")?.speechLocale, "ru-RU")
        XCTAssertEqual(Language.named("en-UK")?.speechLocale, "en-GB")
        XCTAssertEqual(Language.named("pt-PT")?.speechLocale, "pt-PT")
        XCTAssertEqual(Language.named("no")?.speechLocale, "nb-NO")
        XCTAssertEqual(Language.named("zu")?.speechLocale, "zu-ZA")
    }

    // MARK: Decoding

    func testTranslationDecodesTheServerShape() throws {
        let json = """
        {"translation":"Hello","sourceText":"Привет","sourceLang":"ru","targetLang":"en-US","contextUsed":"casual","timestamp":"2026-12-08T10:00:00.000Z"}
        """.data(using: .utf8)!
        let value = try JSONDecoder().decode(TranslationResult.self, from: json)
        XCTAssertEqual(value.translation, "Hello")
        XCTAssertEqual(value.targetLang, "en-US")
        XCTAssertNotNil(ISODate.parse(value.timestamp))
    }

    func testDayOnlySeriesDateParses() throws {
        // Admin usage series are calendar days; a full-ISO parser returns nil
        // and the chart axis silently loses every label.
        let date = try XCTUnwrap(ISODate.parse("2026-12-08"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(calendar.component(.day, from: date), 8)
        XCTAssertEqual(calendar.component(.month, from: date), 12)
    }

    func testBanStatusWithoutReasonStillParses() throws {
        let json = #"{"banned":false}"#.data(using: .utf8)!
        let value = try JSONDecoder().decode(BanStatus.self, from: json)
        XCTAssertFalse(value.banned)
        XCTAssertNil(value.reason)
        XCTAssertTrue(value.isPermanent)
    }

    func testNotificationDefaultsMissingFields() throws {
        let json = #"{"id":"1","title":"Hi"}"#.data(using: .utf8)!
        let value = try JSONDecoder().decode(AppNotification.self, from: json)
        XCTAssertEqual(value.body, "")
        XCTAssertFalse(value.isRead)
    }

    // MARK: Errors

    func testBanErrorReadsAsSomethingAPersonUnderstands() {
        let error = APIError.banned(BanStatus(banned: true, reason: "Spam"))
        XCTAssertEqual(error.errorDescription, "Your account is suspended: Spam")
        XCTAssertFalse(error.requiresSignIn)
    }

    func testUnauthorizedRequiresSignIn() {
        XCTAssertTrue(APIError.unauthorized(nil).requiresSignIn)
        XCTAssertTrue(APIError.transport("offline").isRetryable)
        XCTAssertTrue(APIError.server(status: 503, message: "").isRetryable)
        XCTAssertFalse(APIError.server(status: 400, message: "bad").isRetryable)
    }

    // MARK: Store

    @MainActor
    func testHistoryRecordRoundTripsThroughSwiftData() throws {
        let container = try SlowglotStore.container(inMemory: true)
        let context = ModelContext(container)

        let record = TranslationRecord(
            translatedText: "Hello",
            sourceText: "Привет",
            sourceLangCode: "ru",
            targetLangCode: "en-US",
            userContext: "casual"
        )
        context.insert(record)
        try context.save()

        let stored = try context.fetch(FetchDescriptor<TranslationRecord>())
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.sourceLanguage.name, "Russian")
        XCTAssertEqual(stored.first?.targetLanguage.regionalVariant, "US")
        XCTAssertTrue(stored.first?.matches("hello") ?? false)
        XCTAssertTrue(stored.first?.matches("casual") ?? false)
        XCTAssertFalse(stored.first?.matches("french") ?? true)
    }

    @MainActor
    func testContextsAreSeparateRows() throws {
        let container = try SlowglotStore.container(inMemory: true)
        let context = ModelContext(container)
        context.insert(ContextTemplate(title: "Slack", situation: "Casual US business tone"))
        context.insert(ContextTemplate(title: "Email", situation: "Formal"))
        try context.save()
        XCTAssertEqual(try context.fetch(FetchDescriptor<ContextTemplate>()).count, 2)
    }

    // MARK: Keychain

    func testDeviceIDIsStable() {
        let keychain = Keychain(service: "top.clearn.slowglot.tests")
        keychain.remove(.deviceID)
        let first = keychain.deviceID()
        let second = keychain.deviceID()
        XCTAssertEqual(first, second)
        XCTAssertFalse(first.isEmpty)
        keychain.remove(.deviceID)
    }

    func testKeychainRoundTrip() {
        let keychain = Keychain(service: "top.clearn.slowglot.tests")
        keychain.set("token-123", for: .idToken)
        XCTAssertEqual(keychain.string(for: .idToken), "token-123")
        keychain.remove(.idToken)
        XCTAssertNil(keychain.string(for: .idToken))
    }
}
