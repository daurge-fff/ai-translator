import SwiftUI
import WidgetKit
import ActivityKit

/// The Live Activity that puts dictation in the Dynamic Island and on the Lock
/// Screen. It is deliberately quiet: a mic, the word Listening, and a timer the
/// system runs itself. No waveform, because a waveform would need an update per
/// frame and drain the battery for decoration.
struct DictationLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DictationActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "mic.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Listening")
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 4) {
                        Image(systemName: context.state.isLocked ? "lock.fill" : "lock.open")
                        Text(context.state.isLocked ? "Locked — speak freely" : "Slowglot is turning your voice into text.")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .activityBackgroundTint(Color.black.opacity(0.35))
            .activitySystemActionForegroundColor(.primary)
            .widgetURL(URL(string: "slowglot://translate"))

        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Listening", systemImage: "mic.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.isLocked ? "lock.fill" : "lock.open")
                        Text(context.state.isLocked ? "Locked — speak freely" : "Slowglot is turning your voice into text")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.tint)
            } compactTrailing: {
                Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                    .font(.caption2.monospacedDigit())
            } minimal: {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.tint)
            }
            .widgetURL(URL(string: "slowglot://translate"))
            .keylineTint(.accentColor)
        }
    }
}

@main
struct SlowglotWidgets: WidgetBundle {
    var body: some Widget {
        DictationLiveActivity()
    }
}
