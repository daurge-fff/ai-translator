import Foundation

/// Interface copy in the two languages the app ships.
///
/// The catalogue is keyed by language code and picked from the system: the app
/// follows `Settings → Slowglot → Language`, not an in-app switcher. iOS then
/// supplies the matching bundle, so the About, Terms and Privacy documents are
/// each written out in full rather than machine-translated at runtime.
struct Strings: Sendable {
    let code: String

    // Tabs
    let translate: String
    let contexts: String
    let history: String
    let profile: String

    // Profile sections
    let account: String
    let appearance: String
    let language: String
    let about: String
    let legal: String
    let accountSectionFooter: String
    let appearanceSectionFooter: String
    let languageSectionFooter: String

    // Account
    let signedInWithGoogle: String
    let signOut: String
    let signOutTitle: String
    let signOutMessage: String
    let admin: String
    let adminTitle: String
    let cancel: String

    // Appearance
    let theme: String
    let system: String
    let light: String
    let dark: String
    let accent: String
    let customColor: String

    // Language
    let appLanguage: String
    let appLanguageValue: String
    let followSystem: String
    let openSettings: String
    let legalFooter: String
    let english: String
    let russian: String

    // Behaviour
    let translation: String
    let haptics: String
    let shareAsPicture: String
    let shareAsPictureFooter: String
    let hapticsFooter: String

    // About
    let version: String
    let build: String
    let privacyPolicy: String
    let changelog: String
    let acknowledgements: String
    let terms: String
    let server: String
    let connected: String
    let offline: String
    let checkServer: String

    // Accent names
    let accentBlue: String
    let accentIndigo: String
    let accentPurple: String
    let accentPink: String
    let accentRed: String
    let accentOrange: String
    let accentYellow: String
    let accentGreen: String
    let accentTeal: String

    // Auth
    let signInTitle: String
    let signInSubtitle: String
    let signInWithGoogle: String
    let signInFootnote: String
    let featureSituation: String
    let featureLanguages: String
    let featureSync: String
    let signInFooter: String
    let consentPrefix: String
    let consentTerms: String
    let consentAnd: String
    let consentPrivacy: String
    let consentSuffix: String

    // Translate
    let sourceTextLabel: String
    let sourceLanguage: String
    let targetLanguage: String
    let resultLabel: String
    let sourcePlaceholder: String
    let translationPlaceholder: String
    let situation: String
    let situationPlaceholder: String
    let translateAction: String
    let clearAction: String
    let pasteAction: String
    let copyAction: String
    let copied: String
    let copySource: String
    let shareAction: String
    let swapLanguages: String
    let detectLanguage: String
    let chooseLanguage: String
    let searchLanguages: String
    let translating: String
    let retry: String
    let savedToHistory: String
    let languagePair: String
    let readAloudSource: String
    let readAloudResult: String

    // History
    let historyEmptyTitle: String
    let historyEmptyDescription: String
    let searchHistory: String
    let delete: String
    let deleteAll: String
    let deleteSelected: String
    let select: String
    let doneSelecting: String
    let selected: String
    let deleteAllTitle: String
    let deleteAllMessage: String
    let deleteSelectedTitle: String
    let noResultsTitle: String
    let noResultsDescription: String
    let today: String
    let yesterday: String

    // Contexts
    let contextsEmptyTitle: String
    let contextsEmptyDescription: String
    let newContext: String
    let editContext: String
    let contextTitle: String
    let contextTitlePlaceholder: String
    let contextSituation: String
    let contextSituationPlaceholder: String
    let save: String
    let use: String
    let pin: String
    let unpin: String
    let presets: String
    let myContexts: String

    // Notifications / bans
    let bannedTitle: String
    let bannedMessage: String
    let dismiss: String

    // Inbox
    let notifications: String
    let notificationsEmptyTitle: String
    let notificationsEmptyBody: String
    let markAllRead: String
    let markRead: String
    let notificationUnread: String
    let notificationRead: String
    // Sent log
    let notificationsSent: String
    let notificationsSentEmptyTitle: String
    let notificationsSentEmptyBody: String
    let notificationTargetAll: String
    let notificationTargetEmail: String
    let notificationTargetDevice: String
    let sentBy: String
    let deleteNotificationTitle: String
    let deleteNotificationMessage: String
    let selectAll: String
    let deselectAll: String
    let deleteAllNotificationsTitle: String
    let deleteAllNotificationsMessage: String
    let deleteSelectedNotificationsTitle: String
    let deleteSelectedNotificationsMessage: String

    // Session
    let sessionExpiredTitle: String
    let sessionExpiredMessage: String
    let signInAction: String
    let signInFailedTitle: String
    let adminActionFailedTitle: String

    // Dictation
    let dictationStart: String
    let dictationPreparing: String
    let dictationRecording: String
    let dictationLocked: String
    let dictationSlideToLock: String
    let dictationCancel: String
    let dictationFinish: String
    let dictationMicrophoneDenied: String
    let dictationSpeechDenied: String
    let dictationUnavailable: String

    // Common
    let done: String
    let close: String
    let error: String
    let notNow: String
    let charactersLabel: String
    let more: String

    // Legal documents. Closures, not stored strings: the catalogue is a `let`,
    // and the documents are long enough that copying them into each instance
    // would double the memory for nothing.
    var privacyDocument: String { Legal.privacy(code) }
    var termsDocument: String { Legal.terms(code) }

    /// The catalogue for a language code, falling back to English for anything
    /// the app does not ship.
    static func language(for code: String?) -> Strings {
        let normalised = (code ?? "en").lowercased()
        if normalised.hasPrefix("ru") { return .ru }
        return .en
    }

    /// The catalogue for the language the system is currently showing the app in.
    static func current(_ locale: Locale = .current) -> Strings {
        language(for: locale.language.languageCode?.identifier)
    }
}
