#if os(iOS)
import ActivityKit
import Foundation

/// The data both the app and the widget need while dictation is running.
///
/// `startedAt` lets the Dynamic Island render a timer the system updates every
/// second without waking the app or spending activity updates.
struct DictationActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var isLocked: Bool
    }

    var startedAt: Date
}
#endif
