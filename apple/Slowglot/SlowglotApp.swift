import SwiftUI
import SwiftData
import SlowglotKit

@main
struct SlowglotApp: App {
    @State private var model = AppModel()

    /// One store for the window. If it cannot be opened the app still starts:
    /// history and contexts are conveniences, translation is the product.
    private let container = try? SlowglotStore.container()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.preferences)
                .tint(model.preferences.tint)
                .preferredColorScheme(model.preferences.appearance.colorScheme)
                // `Text(date, format:)` follows the interface language, which is
                // the per-app language iOS chose, not the system locale.
                .environment(\.locale, Locale(identifier: model.strings.code))
                .onOpenURL { url in
                    // A Google redirect, or a slowglot:// handoff from the
                    // share extension. The kit owns the SDK; the app owns the
                    // translator.
                    if !AuthSession.handle(url) {
                        model.open(url)
                    }
                }
                .task { await model.bootstrap() }
                .modifier(AppStore(container: container))
                .onAppear {
                    #if DEBUG
                    DemoFlags.applyLanguage()
                    DemoFlags.apply(to: model.preferences)
                    model.refreshStrings()
                    if let container { DemoFlags.seedIfNeeded(ModelContext(container)) }
                    #endif
                }
                .onReceive(NotificationCenter.default.publisher(for: .didBecomeActive)) { _ in
                    // The per-app language is applied on the next launch; on this
                    // one it can only be read again.
                    model.refreshStrings()
                    // A ban or a warning can arrive while the app is in the
                    // background. Re-reading two light endpoints on activation
                    // means the banner is current without polling.
                    if case .signedIn = model.auth.state, !model.auth.isSigningIn, !model.isDemoSession {
                        Task { await model.refreshServerState() }
                    }
                }
        }
        #if os(macOS)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1040, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
        #endif
    }
}

private extension Notification.Name {
    #if os(iOS)
    static let didBecomeActive = UIApplication.didBecomeActiveNotification
    #elseif os(macOS)
    static let didBecomeActive = NSApplication.didBecomeActiveNotification
    #endif
}

/// Attaches the SwiftData container when it opened successfully.
private struct AppStore: ViewModifier {
    let container: ModelContainer?

    func body(content: Content) -> some View {
        if let container {
            content.modelContainer(container)
        } else {
            content
        }
    }
}

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif
