import SwiftUI

/// The tab chrome per width: a floating phone tab bar on iPhone, the system
/// sidebar on iPad and macOS. The sidebar is the platform's idiom for a wide
/// window; forcing the phone bar there is what makes an iPad app look stretched.
struct AdaptiveTabChrome: ViewModifier {
    let isWide: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(macOS)
        content.tabViewStyle(.sidebarAdaptable)
        #else
        if isWide {
            content.tabViewStyle(.sidebarAdaptable)
        } else {
            content
                .tabViewStyle(.automatic)
                .tabBarMinimizeBehavior(.onScrollDown)
        }
        #endif
    }
}

/// `List` chrome per platform: inset-grouped on iOS, inset on macOS. A modifier
/// so every screen keeps the same line, and the macOS window reads like Settings
/// instead of a spreadsheet. Named after the app to avoid colliding with
/// SwiftUI's own `GroupedListStyle`.
struct SlowglotListChrome: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.listStyle(.insetGrouped)
        #else
        content.listStyle(.inset)
        #endif
    }
}

extension View {
    func slowglotListChrome() -> some View { modifier(SlowglotListChrome()) }

    /// Room for the floating iOS 26 tab bar. Without it the last rows of a
    /// long List can never be scrolled above the glass, which makes them look
    /// cut off and turns the last control into a miss.
    func tabBarContentInset() -> some View {
        #if os(iOS)
        contentMargins(.bottom, 96, for: .scrollContent)
        #else
        self
        #endif
    }
}

extension Color {
    /// The window canvas, per platform. `Color(.systemBackground)` does not exist
    /// on macOS, and painting a fixed white or black would ignore the theme.
    static var slowglotCanvas: Color {
        #if os(iOS)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}


/// The chrome a control on the language bar wears. Liquid glass on iOS, where it
/// is the platform's own material; on macOS `glass` floods the whole control
/// with the accent, which reads as a sticker, so a bordered button is correct.
struct ChromeButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        #if os(iOS)
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .background(.regularMaterial, in: .capsule)
        #else
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .background(.quaternary.opacity(0.4), in: .capsule)
        #endif
    }
}

extension ButtonStyle where Self == ChromeButton {
    static var chrome: ChromeButton { ChromeButton() }
}


/// Settings rows: the icon and its title need air between them. The default
/// `Label` spacing is tight enough that on macOS the glyph touches the text,
/// which is most of why the window read as cramped.
struct SettingsLabelStyle: LabelStyle {
    var spacing: CGFloat = 12

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) {
            configuration.icon
            configuration.title
        }
    }
}
