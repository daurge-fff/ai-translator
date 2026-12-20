import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The recording row that takes the composer's action row while dictating.
///
/// The bar grows out of the trailing corner, where the microphone button was,
/// and folds back into it. The waveform is the only thing that moves — everything
/// else holds still, the way a system control does.
struct DictationBar: View {
    let dictation: DictationController
    let strings: Strings
    var isLocked: Bool = false
    var onCancel: () -> Void
    var onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    var body: some View {
        content
            .animation(motion, value: dictation.phase)
            .animation(motion, value: dictation.failure)
            // When the screen mounts the bar only while it has something to say,
            // this is the transition that carries it out of the microphone.
            .transition(barTransition)
            .onAppear {
                // A screen that mounts the bar only while recording never sees
                // the idle-to-recording change, so the start haptic is owed here.
                if dictation.phase == .recording { Haptics.selection() }
            }
            .onChange(of: dictation.phase) { _, phase in
                if phase == .recording { Haptics.selection() }
            }
            .onDisappear {
                // Leaving the screen must not leave the microphone open. A
                // session that is already finishing is left to its watchdog.
                if dictation.phase == .recording || dictation.phase == .preparing {
                    dictation.cancel()
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let failure = dictation.failure {
            failureRow(failure)
                .transition(failureTransition)
        } else {
            switch dictation.phase {
            case .idle:
                EmptyView()
            case .preparing:
                preparing
                    .transition(barTransition)
            case .recording, .finishing:
                recordingBar
                    .transition(barTransition)
            }
        }
    }

    // MARK: Recording

    private var recordingBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                RecordingDot()
                Text(DictationController.clock(dictation.elapsed))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Image(systemName: isLocked ? "lock.fill" : "lock.open")
                    .font(.caption2)
                    .foregroundStyle(isLocked ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityHidden(true)

            DictationWaveform(levels: dictation.levels)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .accessibilityHidden(true)

            cancelButton
            confirmButton
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(.separator.opacity(0.4), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
        // One announcement for the whole row, then the two buttons; VoiceOver
        // must never walk through thirty-two bars.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            isLocked
                ? "\(strings.dictationRecording), \(DictationController.clock(dictation.elapsed)), \(strings.dictationLocked)"
                : "\(strings.dictationRecording), \(DictationController.clock(dictation.elapsed))"
        )
    }

    private var cancelButton: some View {
        Button {
            onCancel()
        } label: {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(9)
                .background(.fill.quaternary, in: .circle)
                .overlay {
                    Circle().strokeBorder(.separator.opacity(0.4), lineWidth: 0.5)
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(strings.dictationCancel)
    }

    private var confirmButton: some View {
        Button {
            // A double tap must not finish twice: the first one already moved
            // the session to `finishing`.
            guard dictation.phase != .finishing else { return }
            Haptics.success()
            onFinish()
        } label: {
            Image(systemName: "checkmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(9)
                .background(.tint, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(strings.dictationFinish)
        .disabled(dictation.phase == .finishing)
    }

    // MARK: Other states

    private var preparing: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(strings.dictationPreparing)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.thinMaterial, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(.separator.opacity(0.4), lineWidth: 0.5)
        }
        // The capsule sits where the microphone is, even though the row under it
        // is empty, so it appears to come out of the button.
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }

    /// A row rather than a card: a denied permission is a sentence and one way
    /// out, and it must not cover the text the user was writing.
    private func failureRow(_ failure: DictationFailure) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)

            Text(message(for: failure))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            #if os(iOS)
            Button(strings.openSettings) { openSettings() }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.tint)
                .buttonStyle(.plain)
                .fixedSize()
            #endif

            Button {
                dictation.reset()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 24, height: 24)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(strings.dismiss)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.thinMaterial, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.separator.opacity(0.4), lineWidth: 0.5)
        }
    }

    // MARK: Messages

    /// The controller reports a typed failure; the copy is the interface's.
    private func message(for failure: DictationFailure) -> String {
        switch failure {
        case .microphoneDenied: strings.dictationMicrophoneDenied
        case .speechDenied: strings.dictationSpeechDenied
        case .unavailable: strings.dictationUnavailable
        case .audio(let detail): detail
        }
    }

    // MARK: Motion

    /// The bar enters and leaves from the trailing bottom corner. Reduce Motion
    /// keeps the cross-fade and drops the scale, which is the part that moves.
    private var barTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .scale(scale: 0.86, anchor: .bottomTrailing).combined(with: .opacity),
            removal: .scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity)
        )
    }

    private var failureTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .move(edge: .bottom)),
            removal: .opacity
        )
    }

    private var motion: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.16)
            : .spring(response: 0.34, dampingFraction: 0.82)
    }

    #if os(iOS)
    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
    #endif
}

// MARK: - Waveform

/// Thirty-two capsules whose heights are the measured levels.
///
/// The widths are fixed by the design, but a phone narrow enough to run out of
/// room loses gap first and bar width second. Everything is drawn from the same
/// index, so the run always stays symmetric around the centre line.
private struct DictationWaveform: View {
    let levels: [CGFloat]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let barWidth: CGFloat = 2.5
    private let gap: CGFloat = 3
    private let minimumHeight: CGFloat = 3
    private let maximumHeight: CGFloat = 26

    var body: some View {
        GeometryReader { proxy in
            let metrics = metrics(for: proxy.size.width)
            HStack(spacing: metrics.gap) {
                ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
                    Capsule(style: .continuous)
                        .fill(.tint)
                        .frame(width: metrics.bar, height: height(for: level))
                        // The newest bars are the loudest mark on the row; older
                        // ones step back instead of fading into a gradient.
                        .opacity(0.55 + 0.45 * recency(at: index))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(reduceMotion ? nil : .linear(duration: 0.08), value: levels)
        }
    }

    private func height(for level: CGFloat) -> CGFloat {
        let clamped = min(max(level, 0), 1)
        return minimumHeight + clamped * (maximumHeight - minimumHeight)
    }

    private func recency(at index: Int) -> Double {
        guard levels.count > 1 else { return 1 }
        return Double(index) / Double(levels.count - 1)
    }

    private func metrics(for width: CGFloat) -> (bar: CGFloat, gap: CGFloat) {
        let count = CGFloat(levels.count)
        guard count > 1, width > 0 else { return (barWidth, gap) }

        // Fill the row the bar was given, but never into a thick stripe: on a
        // phone this lands around 5–6 pt, on a Mac it stops at 6 and centres.
        var bar = (width - gap * (count - 1)) / count
        var spacing = gap
        if bar < 1.5 {
            bar = 1.5
            spacing = max(0.5, (width - count * bar) / (count - 1))
        }
        return (min(bar, 6), spacing)
    }
}

// MARK: - Dot

/// The red dot with a pulse that travels outward and dies. Drawn on a timeline
/// rather than with a repeating animation so it cannot drift or restart on a
/// redraw; reduce motion drops it entirely and leaves the dot.
private struct RecordingDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    halo(at: context.date)
                }
            }
            Circle()
                .fill(.red)
                .frame(width: 8, height: 8)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private func halo(at date: Date) -> some View {
        let period: TimeInterval = 1.7
        let phase = date.timeIntervalSinceReferenceDate
            .truncatingRemainder(dividingBy: period) / period
        let diameter = 10 + 12 * phase
        // Sine rather than a linear fade: the ring grows and dies in one breath,
        // and the restart is invisible because it begins at zero opacity.
        return Circle()
            .fill(.red.opacity(0.3 * sin(phase * .pi)))
            .frame(width: diameter, height: diameter)
    }
}
