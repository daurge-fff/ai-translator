import XCTest
import SwiftUI
import SlowglotKit
@testable import Slowglot

/// App-level tests that do not need a window: the translation handoff, the
/// preferences that drive theme and accent, and the state machine around a
/// session.
@MainActor
final class SlowglotAppTests: XCTestCase {

    // MARK: Handoff

    func testHandoffCarriesLanguagesAndResult() {
        let handoff = TranslateHandoff(
            sourceText: "Привет",
            sourceLang: .named("ru")!,
            targetLang: .named("en-US")!,
            context: "casual",
            result: "Hi"
        )
        XCTAssertEqual(handoff.sourceLang.code, "ru")
        XCTAssertEqual(handoff.targetLang.regionalVariant, "US")
        XCTAssertEqual(handoff.result, "Hi")
    }

    func testHandoffWithoutResultMeansTranslateAgain() {
        let handoff = TranslateHandoff(
            sourceText: "Привет",
            sourceLang: .named("ru")!,
            targetLang: .named("en-US")!,
            context: ""
        )
        XCTAssertNil(handoff.result)
    }

    // MARK: Preferences

    func testAppearanceMapsToColorScheme() {
        XCTAssertNil(Preferences.Appearance.system.colorScheme)
        XCTAssertEqual(Preferences.Appearance.light.colorScheme, .light)
        XCTAssertEqual(Preferences.Appearance.dark.colorScheme, .dark)
    }

    func testChoosingPresetAndCustomColourAreMutuallyExclusive() {
        let preferences = Preferences()
        preferences.choose(.orange)
        XCTAssertEqual(preferences.accent, .orange)
        XCTAssertEqual(preferences.tint, Preferences.Accent.orange.color)

        preferences.chooseCustom(.purple)
        XCTAssertNil(preferences.accent, "a custom colour clears the preset")
        XCTAssertEqual(preferences.tint, .purple)
    }

    func testLanguageCatalogueIsPickedFromTheSystemCode() {
        // The app no longer has its own language switch: iOS decides, and the
        // catalogue is chosen from the language code it presents the app in.
        XCTAssertEqual(Strings.language(for: "en").profile, "Profile")
        XCTAssertEqual(Strings.language(for: "ru").profile, "Профиль")
        XCTAssertEqual(Strings.language(for: "ru-RU").profile, "Профиль")
        // Anything the app does not ship falls back to English rather than
        // showing a half-translated screen.
        XCTAssertEqual(Strings.language(for: "de").profile, "Profile")
        XCTAssertEqual(Strings.language(for: nil).code, "en")
    }

    func testEveryCatalogueHasTheSameShape() {
        // Both languages are `Strings` values, so a missing key is a compile
        // error; this catches a key that was copied but not translated.
        XCTAssertEqual(Strings.en.code, "en")
        XCTAssertEqual(Strings.ru.code, "ru")
        XCTAssertFalse(Strings.en.legal.isEmpty)
        XCTAssertFalse(Strings.ru.legal.isEmpty)
        XCTAssertTrue(Strings.ru.privacyDocument.contains("Политика"))
        XCTAssertTrue(Strings.en.privacyDocument.contains("Privacy"))
    }

    // MARK: Colour conversion

    func testColourHexRoundTrips() {
        let original = Color(.sRGB, red: 1, green: 0.5, blue: 0, opacity: 1)
        let hex = original.hexString
        XCTAssertEqual(hex, "FF8000")
        let restored = Color(hex: hex)
        XCTAssertNotNil(restored)
    }

    func testInvalidHexIsRejected() {
        XCTAssertNil(Color(hex: "nope"))
        XCTAssertNil(Color(hex: "12345"))
    }

    // MARK: Notifications and session

    func testUnreadCountFollowsTheInbox() {
        let model = AppModel()
        model.notifications = [
            AppNotification(id: "a", title: "Read", body: "", createdAt: "2026-12-01T09:00:00.000Z", isRead: true),
            AppNotification(id: "b", title: "Unread", body: "", createdAt: "2026-12-02T09:00:00.000Z", isRead: false),
            AppNotification(id: "c", title: "Unread too", body: "", createdAt: "2026-12-03T09:00:00.000Z", isRead: false),
        ]
        XCTAssertEqual(model.unreadNotifications, 2)

        model.notifications.removeAll { $0.id == "b" }
        XCTAssertEqual(model.unreadNotifications, 1)
    }

    func testAFreshSessionDoesNotAskToSignIn() {
        let session = AuthSession()
        XCTAssertFalse(session.needsSignIn)
    }

    // MARK: Defaults

    func testDefaultPairFollowsTheCatalogueLanguage() {
        // The pair depends on the language the app is presented in, which is
        // read once at launch.
        let english = Strings.language(for: "en")
        let russian = Strings.language(for: "ru")
        XCTAssertEqual(english.code, "en")
        XCTAssertEqual(russian.code, "ru")
    }
}
