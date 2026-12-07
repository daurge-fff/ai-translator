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
                // Every `Text(date, format:)` and `.formatted()` follows the
                // interface language, not the system one.
                .environment(\.locale, model.preferences.interfaceLanguage.locale)
                .preferredColorScheme(model.preferences.appearance.colorScheme)
                .onOpenURL { url in
                    // Google redirects back through the registered scheme; the
                    // kit owns the SDK, so the app only forwards the URL.
                    AuthSession.handle(url)
                }
                .task { await model.bootstrap() }
                .modifier(AppStore(container: container))
                .onAppear {
                    #if DEBUG
                    DemoFlags.apply(to: model.preferences)
                    if let container { DemoFlags.seedIfNeeded(ModelContext(container)) }
                    #endif
                }
        }
        #if os(macOS)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 980, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
        #endif
    }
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
