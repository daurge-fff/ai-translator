import SwiftUI
import SlowglotKit

/// The window's root: the sign-in gate, the four-tab shell, and the two
/// app-wide banners (a ban, an expired session).
///
/// Everything here is a system container. The tabs are a plain `TabView`; on
/// iPad and macOS it becomes the platform's own sidebar through
/// `.tabViewStyle(.sidebarAdaptable)`.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var signInError: String?

    var body: some View {
        @Bindable var model = model

        Group {
            switch model.auth.state {
            case .restoring:
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background)

            case .signedOut:
                SignInView(error: $signInError)

            case .signedIn:
                signedInShell(selection: $model.selectedTab)
            }
        }
        .animation(.default, value: model.auth.state)
    }

    // MARK: Shell

    private func signedInShell(selection: Binding<AppTab>) -> some View {
        TabView(selection: selection) {
            Tab(model.strings.translate, systemImage: "character.bubble", value: AppTab.translate) {
                NavigationStack {
                    TranslateScreen()
                }
            }

            Tab(model.strings.contexts, systemImage: "text.book.closed", value: AppTab.contexts) {
                NavigationStack {
                    ContextsScreen()
                }
            }

            Tab(model.strings.history, systemImage: "clock.arrow.circlepath", value: AppTab.history) {
                NavigationStack {
                    HistoryScreen()
                }
            }

            Tab(model.strings.profile, systemImage: "person.crop.circle", value: AppTab.profile) {
                NavigationStack {
                    ProfileScreen()
                }
            }
            .badge(model.unreadNotifications)
        }
        #if os(macOS)
        // A sidebar instead of a tab bar: the platform's own idiom for a window
        // this wide, and the reason the macOS build looks like an app rather
        // than a stretched phone.
        .modifier(AdaptiveTabChrome(isWide: true))
        #else
        // On iPhone the plain tab bar is correct; on iPad the system sidebar is.
        // `sidebarAdaptable` on a phone makes the floating bar overlap the
        // content instead of insetting it, so only the wide layout opts in.
        .modifier(AdaptiveTabChrome(isWide: sizeClass == .regular))
        #endif
        .overlay(alignment: .top) {
            BannerHost()
                .padding(.horizontal)
                .padding(.top, 8)
        }
    }
}

/// Bans, an expired session and nothing else. A ban pauses translation but
/// leaves history and settings usable; an expired session says so and offers the
/// Google sheet instead of leaving a token that will never work again.
private struct BannerHost: View {
    @Environment(AppModel.self) private var model
    @State private var dismissedBan = false
    @State private var isSigningIn = false
    @State private var signInFailure: String?

    var body: some View {
        VStack(spacing: 8) {
            if model.ban.banned, !dismissedBan {
                Banner(
                    symbol: "exclamationmark.shield.fill",
                    title: model.strings.bannedTitle,
                    message: model.ban.reason?.isEmpty == false
                        ? model.ban.reason!
                        : model.strings.bannedMessage,
                    tint: .red,
                    action: model.strings.dismiss
                ) {
                    withAnimation { dismissedBan = true }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if model.auth.needsSignIn, !model.isDemoSession {
                Banner(
                    symbol: "key.slash",
                    title: model.strings.sessionExpiredTitle,
                    message: signInFailure ?? model.strings.sessionExpiredMessage,
                    tint: .orange,
                    action: isSigningIn ? nil : model.strings.signInAction
                ) {
                    Task { await signInAgain() }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: model.ban.banned)
        .animation(.default, value: model.auth.needsSignIn)
        .onChange(of: model.ban.banned) { _, banned in
            if banned { dismissedBan = false }
        }
    }

    private func signInAgain() async {
        guard !isSigningIn else { return }
        isSigningIn = true
        defer { isSigningIn = false }
        if let failure = await model.auth.signIn() {
            signInFailure = failure
            return
        }
        signInFailure = nil
        await model.didSignIn()
    }
}

/// A system-shaped notice: `.regularMaterial` is the platform's own glass, not a
/// hand-painted blur.
struct Banner: View {
    let symbol: String
    let title: String
    let message: String
    var tint: Color = .orange
    var action: String?
    var onAction: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if let action, let onAction {
                Button(action, action: onAction)
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.borderless)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.separator, lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
    }
}
