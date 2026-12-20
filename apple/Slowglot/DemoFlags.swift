import Foundation
import SwiftData
#if DEBUG
import SlowglotKit
#endif

/// Launch arguments that make a build reproducible for screenshots and UI work.
///
/// Only present in `DEBUG`: a release build ignores every flag, so nothing in
/// this file can change what a real user sees.
enum DemoFlags {
    /// `-demoSession` — signed in with a fixed profile, no token.
    static var demoSession: Bool {
        #if DEBUG
        return contains("-demoSession") || UserDefaults.standard.bool(forKey: "demo.session")
        #else
        return false
        #endif
    }
    /// `-appearance dark` / `light` / `system`
    static var appearance: String? { value(after: "-appearance") }
    /// `-interface ru` — forces the interface copy. The real app follows the
    /// per-app language in Settings, which a launch argument cannot change.
    static var interface: String? { value(after: "-interface") }
    /// `-accent orange`
    static var accent: String? { value(after: "-accent") }
    /// `-language ru` — overrides `AppleLanguages` for this launch, which is the
    /// same key iOS uses for the per-app language. Written before the first
    /// frame so the catalogue is picked up immediately.
    @MainActor
    static func applyLanguage() {
        guard let interface else { return }
        let code = interface.lowercased().hasPrefix("ru") ? "ru" : "en"
        UserDefaults.standard.set([code], forKey: "AppleLanguages")
    }

    /// `-prefill` — text placed in the translator at launch.
    static var prefill: String? {
        #if DEBUG
        return value(after: "-prefill") ?? UserDefaults.standard.string(forKey: "demo.prefill")
        #else
        return nil
        #endif
    }
    /// `-signedOut` — shows the sign-in screen without touching the keychain.
    static var signedOut: Bool { contains("-signedOut") }
    /// `-seedSamples` — fills an empty store with a few realistic rows.
    static var seedSamples: Bool { contains("-seedSamples") }
    /// `-tab history|contexts|profile|translate`
    static var tab: String? {
        #if DEBUG
        return value(after: "-tab") ?? UserDefaults.standard.string(forKey: "demo.tab")
        #else
        return nil
        #endif
    }
    /// `-document privacy|terms` — opens a legal document straight away.
    static var document: String? { value(after: "-document") }
    /// `-sheet changelog` — pushes the changelog straight away.
    static var sheet: String? { value(after: "-sheet") }
    /// `-screen admin|notifications` — pushes a screen nested inside Profile.
    static var screen: String? {
        #if DEBUG
        return value(after: "-screen") ?? UserDefaults.standard.string(forKey: "demo.screen")
        #else
        return nil
        #endif
    }

    /// `-adminSection blocked` — opens Admin with the incident log at the top,
    /// for screenshots and for working on that section (DEBUG only).
    static var adminSection: String? {
        #if DEBUG
        return value(after: "-adminSection") ?? UserDefaults.standard.string(forKey: "demo.adminSection")
        #else
        return nil
        #endif
    }
    /// `-adminUsage` — pushes the token-usage screen from Admin, for screenshots
    /// (DEBUG only).
    static var adminUsage: Bool {
        #if DEBUG
        return contains("-adminUsage") || UserDefaults.standard.bool(forKey: "demo.adminUsage")
        #else
        return false
        #endif
    }

    /// `-openFirstIncident` — opens the newest blocked-attempt card, for
    /// screenshots of the expanded state (DEBUG only).
    static var openFirstIncident: Bool {
        #if DEBUG
        return contains("-openFirstIncident") || UserDefaults.standard.bool(forKey: "demo.openFirstIncident")
        #else
        return false
        #endif
    }

    /// `-dictationDemo` — shows the recording bar with synthetic levels, so the
    /// animation can be inspected without a microphone (DEBUG only).
    static var dictationDemo: Bool {
        #if DEBUG
        return contains("-dictationDemo") || UserDefaults.standard.bool(forKey: "demo.dictation")
        #else
        return false
        #endif
    }

    /// `-dictationStart` — opens the microphone a second after launch, so the
    /// audio path can be exercised without a finger (DEBUG only).
    static var dictationStart: Bool { contains("-dictationStart") }

    private static func contains(_ flag: String) -> Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains(flag)
        #else
        return false
        #endif
    }

    private static func value(after flag: String) -> String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: flag), args.index(after: index) < args.endIndex else { return nil }
        return args[args.index(after: index)]
        #else
        return nil
        #endif
    }
}

#if DEBUG
extension DemoFlags {
    /// Applies the launch flags to the preferences. Called once at startup,
    /// before the first frame, so a screenshot run never shows a flash of the
    /// wrong theme.
    @MainActor
    static func apply(to preferences: Preferences) {
        // A screenshot or a UI check must not rewrite the person's own settings.
        guard appearance != nil || accent != nil else { return }
        preferences.disablePersistence()

        switch appearance?.lowercased() {
        case "light": preferences.appearance = .light
        case "dark": preferences.appearance = .dark
        case "system": preferences.appearance = .system
        default: break
        }


        if let accent, let preset = Preferences.Accent(rawValue: accent.lowercased()) {
            preferences.choose(preset)
        }
    }

    /// Fills an empty store with rows that look like a week of real use, so the
    /// empty-state design is not the only thing a screenshot can show. Refuses
    /// to touch a store that already has history.
    @MainActor
    static func seedIfNeeded(_ context: ModelContext) {
        guard seedSamples else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<TranslationRecord>())) ?? 0
        guard existing == 0 else { return }

        let samples: [(String, String, String, String, String, TimeInterval)] = [
            ("Привет! Скинь, пожалуйста, доступ к репозиторию.",
             "Hey! Could you send me access to the repo, please?",
             "ru", "en-US", "Writing to a colleague in Slack, casual US business tone",
             60 * 12),
            ("Я не успеваю к дедлайну, давай сдвинем релиз на пятницу.",
             "I'm not going to make the deadline — can we push the release to Friday?",
             "ru", "en-US", "Writing to a manager, direct but polite",
             60 * 60 * 5),
            ("The football match starts at eight.",
             "Матч по футболу начинается в восемь.",
             "en-UK", "ru", "", 60 * 60 * 26),
            ("Мы уже обсуждали это на прошлой неделе.",
             "We already discussed this last week.",
             "ru", "en-UK", "Formal email to a client",
             60 * 60 * 30),
            ("Ты идёшь на созвон?",
             "Are you joining the call?",
             "ru", "en-US", "Quick message to a teammate",
             60 * 60 * 51),
        ]

        let now = Date()
        for (source, translated, sourceCode, targetCode, situation, offset) in samples {
            context.insert(TranslationRecord(
                translatedText: translated,
                sourceText: source,
                sourceLangCode: sourceCode,
                targetLangCode: targetCode,
                userContext: situation,
                createdAt: now.addingTimeInterval(-offset)
            ))
        }

        let situations = [
            ("Colleague in Slack", "Writing to a teammate in Slack. Casual US English, friendly, no formal address."),
            ("Client email", "Formal business email to a client. Polite, precise, no contractions."),
        ]
        for (index, item) in situations.enumerated() {
            context.insert(ContextTemplate(
                title: item.0,
                situation: item.1,
                isPinned: index == 0,
                createdAt: now.addingTimeInterval(-Double(index) * 3600)
            ))
        }

        try? context.save()
    }
}
#endif
