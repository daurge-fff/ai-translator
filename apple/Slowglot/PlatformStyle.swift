import SwiftUI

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
}
