import SwiftUI
import SlowglotKit

/// The window's root: the sign-in gate, the four-tab shell, and the two
/// app-wide banners (a ban, an expired session).
///
/// Everything here is a system container. The tabs are a plain `TabView`; on
/// iPad and macOS it becomes the platform's own sidebar through
/// `.tabViewStyle(.sidebarAdaptable)`, which is a system behaviour rather than a
/// custom bar.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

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
            Tab(preferences.strings.translate, systemImage: "character.bubble", value: AppTab.translate) {
                NavigationStack {
                    TranslateScreen()
                }
            }

            Tab(preferences.strings.contexts, systemImage: "text.book.closed", value: AppTab.contexts) {
                NavigationStack {
                    ContextsScreen()
                }
            }

            Tab(preferences.strings.history, systemImage: "clock.arrow.circlepath", value: AppTab.history) {
                NavigationStack {
                    HistoryScreen()
                }
            }

            Tab(preferences.strings.profile, systemImage: "person.crop.circle", value: AppTab.profile) {
                NavigationStack {
                    ProfileScreen()
                }
            }
        }
        #if os(macOS)
        // A sidebar instead of a tab bar: the platform's own idiom for a window
        // this wide, and the reason the macOS build looks like an app rather
        // than a stretched phone.
        .tabViewStyle(.sidebarAdaptable)
        #else
        // On iPhone the plain tab bar is correct. `sidebarAdaptable` here makes
        // the floating bar overlap the content instead of insetting it, so only
        // the wide layouts opt in.
        .tabViewStyle(.automatic)
        .tabBarMinimizeBehavior(.onScrollDown)
        #endif
        .overlay(alignment: .top) {
            BannerHost()
                .padding(.horizontal)
                .padding(.top, 8)
        }
    }
}

/// Bans and session expiry, stacked over the content instead of replacing it:
/// a ban pauses translation but leaves history and settings usable.
private struct BannerHost: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @State private var dismissedBan = false

    var body: some View {
        VStack(spacing: 8) {
            if model.ban.banned, !dismissedBan {
                Banner(
                    symbol: "exclamationmark.shield.fill",
                    title: preferences.strings.bannedTitle,
                    message: model.ban.reason?.isEmpty == false
                        ? model.ban.reason!
                        : preferences.strings.bannedMessage,
                    tint: .red,
                    action: preferences.strings.dismiss
                ) {
                    withAnimation { dismissedBan = true }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: model.ban.banned)
        .onChange(of: model.ban.banned) { _, banned in
            if banned { dismissedBan = false }
        }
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
