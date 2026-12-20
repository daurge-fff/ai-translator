import Foundation

#if canImport(ActivityKit) && os(iOS)
@preconcurrency import ActivityKit

/// Owns the Live Activity that appears in the Dynamic Island while dictation is
/// running. The app is the only writer; the widget extension is the reader.
@MainActor
enum DictationActivity {
    static func start() {
        #if DEBUG
        print("DictationActivity enabled: \(ActivityAuthorizationInfo().areActivitiesEnabled)")
        #endif
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        end()

        let attributes = DictationActivityAttributes(startedAt: Date())
        let content = ActivityContent(
            state: DictationActivityAttributes.ContentState(isLocked: false),
            staleDate: Date().addingTimeInterval(300)
        )
        do {
            let activity = try Activity.request(attributes: attributes, content: content)
            #if DEBUG
            print("DictationActivity started: \(activity.id)")
            #endif
        } catch {
            #if DEBUG
            print("DictationActivity failed: \(error)")
            #endif
        }
    }

    static func setLocked(_ locked: Bool) {
        let content = ActivityContent(
            state: DictationActivityAttributes.ContentState(isLocked: locked),
            staleDate: Date().addingTimeInterval(300)
        )
        for activity in Activity<DictationActivityAttributes>.activities {
            Task { await activity.update(content) }
        }
    }

    static func end() {
        for activity in Activity<DictationActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
#else
/// Live Activities do not exist on the Mac; the calls stay harmless so the
/// translator can share one code path.
@MainActor
enum DictationActivity {
    static func start() {}
    static func setLocked(_ locked: Bool) {}
    static func end() {}
}
#endif
