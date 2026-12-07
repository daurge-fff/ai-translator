import Foundation

/// Interface copy in the two languages the app ships. A plain struct rather than
/// `.strings` files: the strings are short, they are read in one place, and the
/// app has no other localized assets. `Strings.ru` is a mirror of `Strings.en`,
/// so a missing key is a compile error instead of a silent fallback.
struct Strings: Sendable {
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
    let english: String
    let russian: String

    // Behaviour
    let translation: String
    let autoTranslate: String
    let autoTranslateFooter: String
    let haptics: String
    let hapticsFooter: String

    // About
    let version: String
    let build: String
    let privacyPolicy: String
    let changelog: String
    let acknowledgements: String
    let server: String
    let connected: String
    let offline: String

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
    let signInFooter: String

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
    let shareAction: String
    let swapLanguages: String
    let detectLanguage: String
    let chooseLanguage: String
    let searchLanguages: String
    let translating: String
    let retry: String
    let savedToHistory: String

    // History
    let historyEmptyTitle: String
    let historyEmptyDescription: String
    let searchHistory: String
    let delete: String
    let deleteAll: String
    let deleteAllTitle: String
    let deleteAllMessage: String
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

    // Common
    let done: String
    let close: String
    let error: String
    let notNow: String

    static let en = Strings(
        translate: "Translate",
        contexts: "Contexts",
        history: "History",
        profile: "Profile",

        account: "Account",
        appearance: "Appearance",
        language: "Language",
        about: "About",
        accountSectionFooter: "Your sign-in is kept on this device only.",
        appearanceSectionFooter: "The accent colours every control in the app.",
        languageSectionFooter: "Changes the interface language, not the translation languages.",

        signedInWithGoogle: "Signed in with Google",
        signOut: "Sign out",
        signOutTitle: "Sign out?",
        signOutMessage: "Your saved translations stay on this device.",
        admin: "Administrator",
        adminTitle: "Admin",
        cancel: "Cancel",

        theme: "Theme",
        system: "System",
        light: "Light",
        dark: "Dark",
        accent: "Accent",
        customColor: "Custom colour",

        appLanguage: "App language",
        english: "English",
        russian: "Russian",

        translation: "Translation",
        autoTranslate: "Translate while typing",
        autoTranslateFooter: "Translates 0.8 seconds after you stop typing.",
        haptics: "Haptic feedback",
        hapticsFooter: "A light tap when a translation completes.",

        version: "Version",
        build: "Build",
        privacyPolicy: "Privacy Policy",
        changelog: "Changelog",
        acknowledgements: "Acknowledgements",
        server: "Server",
        connected: "Connected",
        offline: "Unreachable",

        accentBlue: "Blue",
        accentIndigo: "Indigo",
        accentPurple: "Purple",
        accentPink: "Pink",
        accentRed: "Red",
        accentOrange: "Orange",
        accentYellow: "Yellow",
        accentGreen: "Green",
        accentTeal: "Teal",

        signInTitle: "Slowglot",
        signInSubtitle: "A translator that understands the situation, not just the words.",
        signInWithGoogle: "Sign in with Google",
        signInFooter: "Translation needs an account. Everything you translate stays on this device.",

        sourceTextLabel: "Text",
        sourceLanguage: "From",
        targetLanguage: "To",
        resultLabel: "Translation",
        sourcePlaceholder: "Text to translate",
        translationPlaceholder: "The translation appears here",
        situation: "Situation",
        situationPlaceholder: "Who you are writing to and why",
        translateAction: "Translate",
        clearAction: "Clear",
        pasteAction: "Paste",
        copyAction: "Copy",
        shareAction: "Share",
        swapLanguages: "Swap languages",
        detectLanguage: "Detect language",
        chooseLanguage: "Choose a language",
        searchLanguages: "Search languages",
        translating: "Translating…",
        retry: "Try again",
        savedToHistory: "Saved to history",

        historyEmptyTitle: "No translations yet",
        historyEmptyDescription: "Everything you translate is saved here and stays on this device.",
        searchHistory: "Search history",
        delete: "Delete",
        deleteAll: "Delete all",
        deleteAllTitle: "Delete all history?",
        deleteAllMessage: "Every saved translation on this device will be removed.",
        noResultsTitle: "Nothing matches",
        noResultsDescription: "Try a different word, or search by language.",
        today: "Today",
        yesterday: "Yesterday",

        contextsEmptyTitle: "No situations yet",
        contextsEmptyDescription: "A situation tells the translator who you are writing to, so the tone and terms fit.",
        newContext: "New situation",
        editContext: "Edit situation",
        contextTitle: "Name",
        contextTitlePlaceholder: "Writing to a colleague in Slack",
        contextSituation: "Situation",
        contextSituationPlaceholder: "Who you write to, the tone, which terms to prefer",
        save: "Save",
        use: "Use",
        pin: "Pin",
        unpin: "Unpin",
        presets: "Suggested",
        myContexts: "My situations",

        bannedTitle: "Translation is paused",
        bannedMessage: "Your account is suspended.",
        dismiss: "Dismiss",

        done: "Done",
        close: "Close",
        error: "Something went wrong",
        notNow: "Not now"
    )

    static let ru = Strings(
        translate: "Перевод",
        contexts: "Контексты",
        history: "История",
        profile: "Профиль",

        account: "Аккаунт",
        appearance: "Оформление",
        language: "Язык",
        about: "О приложении",
        accountSectionFooter: "Вход хранится только на этом устройстве.",
        appearanceSectionFooter: "Акцентный цвет применяется ко всем элементам.",
        languageSectionFooter: "Меняет язык интерфейса, а не языки перевода.",

        signedInWithGoogle: "Вход через Google",
        signOut: "Выйти",
        signOutTitle: "Выйти из аккаунта?",
        signOutMessage: "Сохранённые переводы останутся на этом устройстве.",
        admin: "Администратор",
        adminTitle: "Админка",
        cancel: "Отмена",

        theme: "Тема",
        system: "Системная",
        light: "Светлая",
        dark: "Тёмная",
        accent: "Акцент",
        customColor: "Свой цвет",

        appLanguage: "Язык приложения",
        english: "English",
        russian: "Русский",

        translation: "Перевод",
        autoTranslate: "Переводить при вводе",
        autoTranslateFooter: "Перевод через 0,8 секунды после остановки ввода.",
        haptics: "Тактильный отклик",
        hapticsFooter: "Лёгкий отклик, когда перевод готов.",

        version: "Версия",
        build: "Сборка",
        privacyPolicy: "Конфиденциальность",
        changelog: "Что нового",
        acknowledgements: "Благодарности",
        server: "Сервер",
        connected: "Доступен",
        offline: "Недоступен",

        accentBlue: "Синий",
        accentIndigo: "Индиго",
        accentPurple: "Фиолетовый",
        accentPink: "Розовый",
        accentRed: "Красный",
        accentOrange: "Оранжевый",
        accentYellow: "Жёлтый",
        accentGreen: "Зелёный",
        accentTeal: "Бирюзовый",

        signInTitle: "Slowglot",
        signInSubtitle: "Переводчик, который понимает ситуацию, а не только слова.",
        signInWithGoogle: "Войти через Google",
        signInFooter: "Для перевода нужен аккаунт. Всё, что вы переводите, остаётся на устройстве.",

        sourceTextLabel: "Текст",
        sourceLanguage: "Откуда",
        targetLanguage: "Куда",
        resultLabel: "Перевод",
        sourcePlaceholder: "Текст для перевода",
        translationPlaceholder: "Здесь появится перевод",
        situation: "Ситуация",
        situationPlaceholder: "Кому вы пишете и зачем",
        translateAction: "Перевести",
        clearAction: "Очистить",
        pasteAction: "Вставить",
        copyAction: "Копировать",
        shareAction: "Поделиться",
        swapLanguages: "Поменять языки",
        detectLanguage: "Определить язык",
        chooseLanguage: "Выберите язык",
        searchLanguages: "Поиск языков",
        translating: "Перевожу…",
        retry: "Повторить",
        savedToHistory: "Сохранено в историю",

        historyEmptyTitle: "Переводов пока нет",
        historyEmptyDescription: "Всё, что вы переведёте, сохранится здесь и останется на устройстве.",
        searchHistory: "Поиск по истории",
        delete: "Удалить",
        deleteAll: "Удалить всё",
        deleteAllTitle: "Удалить всю историю?",
        deleteAllMessage: "Все сохранённые переводы на этом устройстве будут удалены.",
        noResultsTitle: "Ничего не найдено",
        noResultsDescription: "Попробуйте другое слово или поиск по языку.",
        today: "Сегодня",
        yesterday: "Вчера",

        contextsEmptyTitle: "Ситуаций пока нет",
        contextsEmptyDescription: "Ситуация объясняет переводчику, кому вы пишете, чтобы тон и термины подходили.",
        newContext: "Новая ситуация",
        editContext: "Изменить ситуацию",
        contextTitle: "Название",
        contextTitlePlaceholder: "Пишу коллеге в Slack",
        contextSituation: "Ситуация",
        contextSituationPlaceholder: "Кому пишете, какой тон, какие термины предпочесть",
        save: "Сохранить",
        use: "Использовать",
        pin: "Закрепить",
        unpin: "Открепить",
        presets: "Готовые",
        myContexts: "Мои ситуации",

        bannedTitle: "Перевод приостановлен",
        bannedMessage: "Ваш аккаунт заблокирован.",
        dismiss: "Понятно",

        done: "Готово",
        close: "Закрыть",
        error: "Что-то пошло не так",
        notNow: "Не сейчас"
    )
}
