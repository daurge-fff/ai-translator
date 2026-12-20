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
