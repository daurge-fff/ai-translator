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
struct TranslateHandoff: Hashable, Identifiable {
    let id = UUID()
    var sourceText: String
    var sourceLang: Language
    var targetLang: Language
    var context: String
    /// A saved answer, if the row already has one. Restoring it costs no request.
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

    var selectedTab: AppTab = .translate
    /// Set by History/Contexts, consumed by Translate.
    var handoff: TranslateHandoff?
    /// Set to jump to the translator after applying a context.
    var pendingContext: String?

    var ban: BanStatus = .clear
    var unreadNotifications = 0
    var serverReachable: Bool?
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
        Task {
            await api.setUnauthorizedHandler { [weak auth] in
                await auth?.renewedToken()
            }
        }
    }

    // MARK: Startup

    /// Restore the session, push the token into the client, then refresh the
    /// values the chrome shows. Safe to call more than once.
    func bootstrap() async {
        #if DEBUG
        // `-demoSession` (scheme argument or `open --args -demoSession`) skips
        // Google so the UI can be worked on offline. Release builds have no
        // such path.
        if DemoFlags.demoSession {
            isDemoSession = true
            auth.enterDemoSession()
            // A demo profile still uses a token already on the device, so the
            // screens run against the real server when one is available.
            applyDemoTab()
            await api.setIDToken(Keychain.shared.string(for: .idToken))
            serverReachable = await api.health() != nil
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

    #if DEBUG
    /// `-tab profile` opens a screen directly. Applied after the session is
    /// settled, because the tab bar does not exist until then and an early
    /// selection is dropped when it is created.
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

    func didSignIn() async {
        await api.setIDToken(auth.currentToken)
        await refreshServerState()
    }

    func didSignOut() {
        Task { await api.setIDToken(nil) }
        ban = .clear
        unreadNotifications = 0
        selectedTab = .translate
    }

    func refreshServerState() async {
        async let banStatus = try? api.banStatus()
        async let notifications = try? api.notifications()
        ban = (await banStatus) ?? .clear
        let list = (await notifications) ?? []
        unreadNotifications = list.filter { !$0.isRead }.count
        serverReachable = await api.health() != nil
    }

    // MARK: Language defaults

    /// The pair shown on a fresh translator screen: the interface language, or
    /// English when the interface is English, and Russian as the other side.
    var defaultPair: (source: Language, target: Language) {
        let russian = Language.named("ru") ?? .auto
        let english = Language.named("en-US") ?? .auto
        if preferences.interfaceLanguage == .russian {
            return (english, russian)
        }
        return (russian, english)
    }
}
