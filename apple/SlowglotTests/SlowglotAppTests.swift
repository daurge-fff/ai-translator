import XCTest
import SwiftUI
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

    func testInterfaceLanguageSwitchesTheWholeCopyTable() {
        let preferences = Preferences()
        preferences.interfaceLanguage = .english
        XCTAssertEqual(preferences.strings.profile, "Profile")
        preferences.interfaceLanguage = .russian
        XCTAssertEqual(preferences.strings.profile, "Профиль")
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

    // MARK: Defaults

    func testDefaultPairSwapsWithTheInterfaceLanguage() {
        let model = AppModel()
        model.preferences.interfaceLanguage = .english
        XCTAssertEqual(model.defaultPair.source.code, "ru")
        XCTAssertEqual(model.defaultPair.target.code, "en-US")

        model.preferences.interfaceLanguage = .russian
        XCTAssertEqual(model.defaultPair.source.code, "en-US")
        XCTAssertEqual(model.defaultPair.target.code, "ru")
    }
}
