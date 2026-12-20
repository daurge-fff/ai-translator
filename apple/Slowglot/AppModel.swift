import SwiftUI
import SlowglotKit

/// What the selected tab is showing. Kept as a value type so a deep link or a
/// history row can drive the tab without reaching into a view.
enum AppTab: Hashable {
    case translate
    case contexts
    case history
    case profile
}

/// A translation handed from History or Contexts to the translator.
///
/// `result` is the point: reopening a history row shows the stored answer and
/// spends no request. `reopen` is only set when the source text has no answer,
/// and even then the translator asks before translating.
struct TranslateHandoff: Hashable, Identifiable {
    let id = UUID()
    var sourceText: String
    var sourceLang: Language
    var targetLang: Language
    var context: String
    /// A saved answer, if the row already has one.
    var result: String?
}

/// App-wide state: the session, the preferences, and the few values screens
/// exchange. Individual screens keep their own local state.
@MainActor
@Observable
final class AppModel {
    let api: APIClient
    let auth: AuthSession
    var preferences = Preferences()

    /// The catalogue for the language iOS is showing the app in.
    private(set) var strings: Strings = .current()

    var selectedTab: AppTab = .translate
    /// Set by History/Contexts, consumed by Translate.
    var handoff: TranslateHandoff?
    /// Set to jump to the translator after applying a context.
    var pendingContext: String?

    var ban: BanStatus = .clear
    /// The signed-in account's inbox, newest first. Kept here rather than in the
    /// notifications screen so the Profile row and the tab badge stay correct
    /// after the sheet is closed.
    var notifications: [AppNotification] = []
    var unreadNotifications: Int { notifications.filter { !$0.isRead }.count }
    /// Nil until the first check finishes.
    var serverReachable: Bool?
    var isCheckingServer = false

    /// `true` when the app was started with a demo profile (DEBUG builds only).
    /// Requests behave normally but a 401 no longer signs the user out, because
    /// there is no account to sign out of.
    private(set) var isDemoSession = false

    init() {
        let api = APIClient()
        let auth = AuthSession()
        self.api = api
        self.auth = auth

        // A stale hour-old token is renewed once, transparently, before the user
        // ever sees a 401. The closure holds the session weakly: the client
        // outlives the view tree, the session is owned by the app model.
        let renew: @Sendable () async -> String? = { [weak auth] in
            await auth?.renewedToken()
        }
        Task { await api.setUnauthorizedHandler(renew) }
    }

    // MARK: Startup

    /// Restore the session, push the token into the client, then refresh the
    /// values the chrome shows. Safe to call more than once.
    func bootstrap() async {
        refreshStrings()

        #if DEBUG
        // `-demoSession` (scheme argument or `open --args -demoSession`) skips
        // Google so the UI can be worked on offline. Release builds have no
        // such path.
        if DemoFlags.signedOut {
            auth.forceSignedOut()
            return
        }

        if DemoFlags.demoSession {
            isDemoSession = true
            auth.enterDemoSession()
            applyDemoTab()
            // A demo profile still uses a token already on the device, so the
            // screens run against the real server when one is available.
            await api.setIDToken(Keychain.shared.string(for: .idToken))
            await checkServer()
            return
        }
        #endif

        await auth.restore()
        #if DEBUG
        applyDemoTab()
        #endif
        await api.setIDToken(auth.currentToken)
        guard case .signedIn = auth.state else { return }
        await refreshServerState()
    }

    func didSignIn() async {
        await api.setIDToken(auth.currentToken)
        await refreshServerState()
    }

    func didSignOut() {
        Task { await api.setIDToken(nil) }
        ban = .clear
        notifications = []
        selectedTab = .translate
    }

    func refreshServerState() async {
        async let banStatus = try? api.banStatus()
        async let inbox = try? api.notifications()
        ban = (await banStatus) ?? .clear
        // A failed read keeps the last known inbox: the badge should not vanish
        // because the network blinked.
        if let inbox = await inbox { notifications = inbox }
        await checkServer()
    }

    // MARK: Notifications

    /// Reloads the inbox without touching the ban or the reachability row, so
    /// pull-to-refresh in the notifications screen is cheap.
    func refreshNotifications() async {
        notifications = (try? await api.notifications()) ?? notifications
    }

    /// Marks a notification read locally first and then tells the server. The
    /// badge should drop the moment the row is tapped, not after a round trip.
    func markNotificationRead(_ id: String) async {
        guard let index = notifications.firstIndex(where: { $0.id == id }),
              !notifications[index].isRead else { return }
        notifications[index] = AppNotification(
            id: notifications[index].id,
            title: notifications[index].title,
            body: notifications[index].body,
            createdAt: notifications[index].createdAt,
            isRead: true
        )
        try? await api.markNotificationRead(id)
    }

    /// Reads everything currently unread. One request per row is what the
    /// backend offers, so they run together rather than in sequence.
    func markAllNotificationsRead() async {
        let unread = notifications.filter { !$0.isRead }
        guard !unread.isEmpty else { return }
        notifications = notifications.map {
            AppNotification(
                id: $0.id,
                title: $0.title,
                body: $0.body,
                createdAt: $0.createdAt,
                isRead: true
            )
        }
        await withTaskGroup(of: Void.self) { group in
            for item in unread {
                group.addTask { [api] in
                    try? await api.markNotificationRead(item.id)
                }
            }
        }
    }

    /// Removes one notification locally, then on the server. Used by the admin
    /// log, where deleting is the only action.
    func deleteNotification(_ id: String) async {
        notifications.removeAll { $0.id == id }
        try? await api.deleteNotification(id)
    }

    /// The reachability row in Profile. `health` is unauthenticated, so this
    /// answers even when the token is the thing that is wrong.
    func checkServer() async {
        isCheckingServer = true
        defer { isCheckingServer = false }
        serverReachable = await api.health() != nil
    }

    /// Reads the language the system is presenting the app in. Called at launch
    /// and again when the window becomes active, because iOS can change it
    /// while the app is in the background. Changing it relaunches the app.
    func refreshStrings() {
        let current = Strings.current()
        if current.code != strings.code {
            strings = current
        }
    }

    // MARK: Language defaults

    /// The pair shown on a fresh translator screen: Russian to English for an
    /// English interface, and the other way for a Russian one.
    var defaultPair: (source: Language, target: Language) {
        let russian = Language.named("ru") ?? .auto
        let english = Language.named("en-US") ?? .auto
        if strings.code == "ru" {
            return (english, russian)
        }
        return (russian, english)
    }

    #if DEBUG
    /// `-tab profile` opens a screen directly. Applied after the session is
    /// settled, because the tab bar does not exist until then.
    private func applyDemoTab() {
        switch DemoFlags.tab?.lowercased() {
        case "contexts": selectedTab = .contexts
        case "history": selectedTab = .history
        case "profile": selectedTab = .profile
        case "translate": selectedTab = .translate
        default: break
        }
    }
    #endif
}
