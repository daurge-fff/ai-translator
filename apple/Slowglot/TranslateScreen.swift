import SwiftUI
import SwiftData
import AVFoundation
import SlowglotKit

/// The translator.
///
/// The shape follows the built-in Translate app: one calm field for what you are
/// writing, and — once there is something to show — a result card that appears
/// underneath with its own actions. Nothing is boxed until it has a reason to be:
/// the input floats on the page, and the card carries the answer so the eye has
/// somewhere to land.
///
/// The language pair is a single capsule with the swap control inside it, because
/// "what goes in, what comes out" is one decision. The action row is glass and
/// floats above the tab bar, so it never covers text and never costs a row of
/// pixels when there is nothing to do.
struct TranslateScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.modelContext) private var context

    @State private var sourceText = ""
    @State private var result = ""
    @State private var sourceLang: Language = .auto
    @State private var targetLang: Language = .auto
    @State private var situation = ""
    @State private var situationTitle = ""
    @State private var isTranslating = false
    @State private var errorMessage: String?
    @State private var lastRequest: TranslateRequest?
    @State private var pickingSide: LanguageSide?
    @State private var showingSituation = false
    @State private var copied = false
    @State private var speaking: Speaking?
    @State private var isEditing = false
    @FocusState private var sourceFocused: Bool
    @State private var dictation = DictationController()
    @State private var dictationBase = ""
    @State private var dictationLocked = false
    @State private var translateAfterDictation = false

    private var strings: Strings { model.strings }

    /// Dismisses the keyboard and the caret wherever the focus happens to be.
    ///
    /// The editor is a `UITextView`/`NSTextView`, so `FocusState` cannot reach
    /// into it: on iOS the responder chain is the reliable route, and on the Mac
    /// the window has to be told to give up its first responder. Without the
    /// macOS branch tapping the page did nothing at all, which is why the caret
    /// stayed in the field.
    private func hideKeyboard() {
        sourceFocused = false
        #if os(iOS)
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
        )
        #elseif os(macOS)
        NSApp.keyWindow?.makeFirstResponder(nil)
        #endif
        isEditing = false
    }

    private enum LanguageSide: String, Identifiable {
        case source, target
        var id: String { rawValue }
    }

    private enum Speaking: Equatable {
        case source, result
    }

    /// Everything that changes what the translation should be. `task(id:)` runs
    /// again whenever it changes, which is the debounce trigger.
    private struct Signature: Hashable {
        var text: String
        var source: String
        var target: String
        var situation: String
    }

    private var signature: Signature {
        Signature(text: sourceText, source: sourceLang.code, target: targetLang.code, situation: situation)
    }

    private var trimmedSource: String {
        sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasResult: Bool { !result.isEmpty && errorMessage == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                languagePair
                    .padding(.top, 4)

                composer
                    .padding(.top, 18)

                if let errorMessage {
                    errorCard(errorMessage)
                        .padding(.top, 16)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else if isTranslating && result.isEmpty {
                    thinkingPlaceholder
                        .padding(.top, 20)
                        .transition(.opacity)
                } else if hasResult {
                    resultCard
                        .padding(.top, 18)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .bottom)),
                            removal: .opacity
                        ))
                }

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .scrollBounceBehavior(.always)
        .background {
            // A tap on the page ends editing. The shape has to be filled enough
            // to take hits on macOS, where `Color.clear` in a background is
            // ignored by the hit test.
            Rectangle()
                .fill(Color.black.opacity(0.001))
                .contentShape(.rect)
                .onTapGesture { hideKeyboard() }
        }
        .background { canvas }
        .simultaneousGesture(
            // A tap anywhere on the page dismisses. The gesture is simultaneous so
            // buttons still fire; when the tap lands in the editor the caret comes
            // back on the next pass, which is the behaviour a user expects.
            TapGesture().onEnded { hideKeyboard() }
        )
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .navigationTitle(strings.translate)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .animation(.snappy(duration: 0.28), value: hasResult)
        .animation(.snappy(duration: 0.28), value: errorMessage)
        .task(id: signature) { await debouncedTranslate() }
        .sheet(item: $pickingSide) { side in
            NavigationStack {
                LanguagePicker(
                    selection: side == .source ? $sourceLang : $targetLang,
                    includeAuto: side == .source,
                    strings: strings
                )
            }
        }
        .sheet(isPresented: $showingSituation) {
            NavigationStack {
                SituationPickerSheet(
                    selection: $situation,
                    title: $situationTitle,
                    strings: strings
                )
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(strings.done) { hideKeyboard() }
            }
        }
        .onAppear(perform: applyDefaults)
        .onChange(of: model.handoff?.id) { _, _ in restoreHandoff() }
        .onChange(of: sourceLang) { _, _ in rememberPair() }
        .onChange(of: targetLang) { _, _ in rememberPair() }
        .onChange(of: dictation.transcript) { _, spoken in
            guard dictation.phase != .idle else { return }
            sourceText = joiningDictation(base: dictationBase, spoken: spoken)
        }
        .onChange(of: dictation.phase) { _, phase in
            guard phase == .idle else { return }
            // The recognizer may deliver one last finalized phrase after `stop`,
            // so the base text is only safe to drop once the engine is idle.
            dictationLocked = false
            dictationBase = ""
            DictationActivity.end()
            if translateAfterDictation {
                translateAfterDictation = false
                Task { await translateNow(force: true) }
            }
        }
        .onChange(of: model.pendingContext) { _, new in
            if let new {
                situation = new.text
                situationTitle = new.title
                model.pendingContext = nil
            }
        }
        .onDisappear {
            Speech.stop()
            dictation.cancel()
        }
    }

    // MARK: Canvas

    /// A very soft wash of the accent behind the top of the page. It gives the
    /// screen depth without drawing a shape: two blurred gradients the system
    /// renders, no image, no material.
    private var canvas: some View {
        ZStack {
            Color.slowglotCanvas
            RadialGradient(
                colors: [preferences.tint.opacity(0.13), .clear],
                center: .init(x: 0.5, y: -0.1),
                startRadius: 0,
                endRadius: 520
            )
            // A second wash from the bottom keeps the page from fading to bare
            // black under the tab bar on a phone.
            RadialGradient(
                colors: [preferences.tint.opacity(0.06), .clear],
                center: .init(x: 0.5, y: 1.1),
                startRadius: 0,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
    }

    // MARK: Language pair

    private var languagePair: some View {
        HStack(spacing: 8) {
            languageButton(side: .source, language: sourceLang)
                .buttonStyle(.glass)
                .tint(.primary)
                .frame(maxWidth: .infinity)

            Button {
                swapLanguages()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.body.weight(.semibold))
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .controlSize(.small)
            .disabled(sourceLang.isAuto)
            .accessibilityLabel(strings.swapLanguages)

            languageButton(side: .target, language: targetLang)
                .buttonStyle(.glass)
                .tint(.primary)
                .frame(maxWidth: .infinity)
        }
    }

    private func languageButton(side: LanguageSide, language: Language) -> some View {
        Button {
            pickingSide = side
        } label: {
            VStack(spacing: 2) {
                Text(side == .source ? strings.sourceLanguage : strings.targetLanguage)
                    .font(.caption2)
                    .foregroundStyle(.primary)
                HStack(spacing: 5) {
                    if !language.flag.isEmpty {
                        Text(language.flag)
                            .font(.subheadline)
                    }
                    Text(language.isAuto && side == .source ? strings.detectLanguage : language.shortName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .accessibilityLabel(
            side == .source
                ? "\(strings.sourceLanguage): \(language.displayName)"
                : "\(strings.targetLanguage): \(language.displayName)"
        )
    }

    // MARK: Composer

    /// The writing area: no frame, no fill, just type on the page, so the words
    /// are the loudest thing on screen.
    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The system field, grown vertically. It measures itself, so a
            // wrapped paragraph can never run under the action row, and there
            // is no UIKit view to keep in sync with SwiftUI's layout.
            TextField(strings.sourcePlaceholder, text: $sourceText, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.title2)
                .lineLimit(1...12)
                .fixedSize(horizontal: false, vertical: true)
                .focused($sourceFocused)
                .padding(.top, 8)
                .onChange(of: sourceFocused) { _, focused in
                    withAnimation(.snappy(duration: 0.2)) { isEditing = focused }
                }
                .accessibilityLabel(strings.sourcePlaceholder)

            // Pushes the actions to the floor of the panel, so an empty screen
            // does not look like a label floating in a box.
            Spacer(minLength: 0)

            ZStack(alignment: .trailing) {
                // Kept mounted while recording: the drag that started the
                // session is still live on this row, and removing it would
                // cancel the release before it can finish or lock.
                composerControls
                    .opacity(dictation.phase == .idle && dictation.failure == nil ? 1 : 0)
                    .accessibilityHidden(dictation.phase != .idle || dictation.failure != nil)

                if dictation.phase != .idle || dictation.failure != nil {
                    DictationBar(
                        dictation: dictation,
                        strings: strings,
                        isLocked: dictationLocked,
                        onCancel: cancelDictation,
                        onFinish: finishDictation
                    )
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.88, anchor: .bottomTrailing).combined(with: .opacity),
                        removal: .scale(scale: 0.94, anchor: .bottomTrailing).combined(with: .opacity)
                    ))
                }
            }
            .animation(.snappy(duration: 0.28, extraBounce: 0.08), value: dictation.phase)
            .animation(.snappy(duration: 0.28), value: dictation.failure == nil)
            .padding(.top, 6)
        }
        .padding(16)
        .frame(
            maxWidth: .infinity,
            minHeight: sourceText.isEmpty && !isEditing && dictation.phase == .idle ? 300 : 0,
            alignment: .topLeading
        )
        .background {
            RoundedRectangle(cornerRadius: 22)
                .fill(.thinMaterial)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(
                    isEditing ? AnyShapeStyle(.tint.opacity(0.55)) : AnyShapeStyle(.separator.opacity(0.45)),
                    lineWidth: isEditing ? 1.2 : 0.5
                )
        }
        .overlay(alignment: .bottomTrailing) {
            // Telegram's hint, and the only place the lock gesture is named.
            // It is visible exactly while a hold is still cancellable.
            if dictation.phase == .recording, !dictationLocked {
                Label(strings.dictationSlideToLock, systemImage: "chevron.up")
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.trailing, 4)
                    .offset(y: -62)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.snappy(duration: 0.2), value: dictationLocked)
        .animation(.snappy(duration: 0.25), value: isEditing)
        .animation(.snappy(duration: 0.25), value: hasResult)
        .animation(.snappy(duration: 0.25), value: sourceText.isEmpty)
    }

    private var composerControls: some View {
        HStack(spacing: 10) {
            if sourceText.isEmpty {
                Button {
                    pasteFromClipboard()
                } label: {
                    Label(strings.pasteAction, systemImage: "doc.on.clipboard")
                        .font(.subheadline.weight(.medium))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .disabled(clipboardIsEmpty)
                .transition(.opacity)
            } else {
                Text("\(sourceText.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.tint.opacity(0.12), in: .capsule)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: sourceText.count)
                    .accessibilityLabel("\(sourceText.count) \(strings.charactersLabel)")

                Button {
                    speak(sourceText, as: sourceLang, .source)
                } label: {
                    Image(systemName: speaking == .source ? "speaker.wave.2.fill" : "speaker.wave.2")
                        .font(.body.weight(.medium))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .accessibilityLabel(strings.readAloudSource)

                Button {
                    withAnimation(.snappy) {
                        sourceText = ""
                        result = ""
                        errorMessage = nil
                        lastRequest = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.medium))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .accessibilityLabel(strings.clearAction)
            }

            Spacer(minLength: 0)

            situationChip

            if dictation.isAvailable {
                dictationButton
            }
        }
    }

    /// The microphone sits at the trailing edge, where the thumb is and where
    /// the platform's own composers put it.
    private var dictationButton: some View {
        DictationMicButton(
            strings: strings,
            tint: preferences.tint,
            onPress: startDictation,
            onLock: lockDictation,
            onRelease: finishDictation
        )
    }

    /// The situation as a chip rather than a full-width row: it is a modifier on
    /// the translation, not a step someone has to take every time.
    private var situationChip: some View {
        Button {
            showingSituation = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: situation.isEmpty ? "text.book.closed" : "text.book.closed.fill")
                    .font(.footnote)
                Text(situationChipTitle)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(.primary)
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.glass)
        .tint(.primary)
        .accessibilityLabel("\(strings.situation): \(situationChipTitle)")
    }

    /// The chip names the situation, not its instructions. A saved situation
    /// carries a title; free text has none, so the text itself is the best label.
    private var situationChipTitle: String {
        if !situationTitle.isEmpty { return situationTitle }
        return situation.isEmpty ? strings.situation : situation
    }

    /// History stores the situation text, not its title. Resolve the title from
    /// the user's saved situations so reopening a row restores the same chip.
    private func storedSituationTitle(for text: String) -> String {
        guard !text.isEmpty else { return "" }
        let descriptor = FetchDescriptor<ContextTemplate>(
            predicate: #Predicate { $0.situation == text }
        )
        if let title = (try? context.fetch(descriptor))?.first?.title, !title.isEmpty {
            return title
        }
        return SituationTitles.title(for: text)
    }

    // MARK: Result

    private var thinkingPlaceholder: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(strings.translating)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }

    /// The answer on its own material card, with a tint rule on the leading edge
    /// and the actions underneath — the same shape as the system Translate app,
    /// built from a system material rather than a drawn rectangle.
    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(result)
                .font(.title3)
                .lineSpacing(2)
                .textSelection(.enabled)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                resultAction(
                    symbol: speaking == .result ? "speaker.wave.2.fill" : "speaker.wave.2",
                    label: strings.readAloudResult
                ) {
                    speak(result, as: targetLang, .result)
                }

                resultAction(
                    symbol: copied ? "checkmark" : "doc.on.doc",
                    label: strings.copyAction
                ) {
                    copyResult()
                }

                ShareLink(item: result) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.medium))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .accessibilityLabel(strings.shareAction)

                Spacer(minLength: 0)

                if isTranslating {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
        }
        .background(.thinMaterial, in: .rect(cornerRadius: 20))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(AnyShapeStyle(.tint))
                .frame(width: 3)
                .padding(.vertical, 16)
                .padding(.leading, 1)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.separator.opacity(0.4), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }

    private func resultAction(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 44, height: 44)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass)
        .tint(.primary)
        .accessibilityLabel(label)
    }

    private func errorCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(message)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.footnote)
            .foregroundStyle(.red)

            HStack(spacing: 10) {
                Button(strings.retry) {
                    Task { await translateNow(force: true) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(strings.copySource) {
                    copyToClipboard(sourceText)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.thinMaterial, in: .rect(cornerRadius: 18))
    }

    // MARK: Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if !preferences.autoTranslate {
            VStack(spacing: 0) {
                Divider().opacity(0.5)
                Button {
                    Task { await translateNow(force: true) }
                } label: {
                    HStack(spacing: 8) {
                        if isTranslating { ProgressView().controlSize(.small) }
                        Text(isTranslating ? strings.translating : strings.translateAction)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .disabled(trimmedSource.isEmpty || isTranslating)
            }
            .background(.bar)
        }
    }

    // MARK: Behaviour

    private func applyDefaults() {
        #if DEBUG
        if let prefill = DemoFlags.prefill, sourceText.isEmpty {
            sourceText = prefill
        }
        if DemoFlags.dictationDemo {
            // A deterministic shape: loud, then quiet, like a sentence with
            // pauses. The bar only needs levels to lay out and animate.
            let levels = (0..<32).map { index -> CGFloat in
                let x = Double(index) / 31
                return CGFloat(0.18 + 0.62 * abs(sin(x * .pi * 2.4)) * (1 - 0.35 * x))
            }
            dictation.simulateRecording(elapsed: 7.4, levels: levels)
        }
        if DemoFlags.dictationStart {
            Task {
                try? await Task.sleep(for: .seconds(1))
                startDictation()
                lockDictation()
            }
        }
        #endif

        // A handoff from history carries its own pair and wins.
        if model.handoff == nil {
            if let savedSource = preferences.sourceLangCode.flatMap(Language.named),
               let savedTarget = preferences.targetLangCode.flatMap(Language.named) {
                sourceLang = savedSource
                targetLang = savedTarget
            } else {
                let pair = model.defaultPair
                sourceLang = pair.source
                targetLang = pair.target
            }
        }
        restoreHandoff()
    }

    /// Remembers the pair the moment it changes, so a relaunch opens on the same
    /// two languages. The debounce is untouched: this only stores codes.
    private func rememberPair() {
        guard !sourceLang.isAuto || !targetLang.isAuto else { return }
        preferences.sourceLangCode = sourceLang.code
        preferences.targetLangCode = targetLang.code
    }

    private func swapLanguages() {
        let previousSource = sourceLang
        withAnimation(.snappy) {
            sourceLang = targetLang
            targetLang = previousSource.isAuto ? (Language.named("en-US") ?? targetLang) : previousSource
            // The card now describes the wrong direction, so it goes.
            result = ""
            lastRequest = nil
        }
        Haptics.selection()
    }

    private func restoreHandoff() {
        guard let handoff = model.handoff else { return }
        sourceText = handoff.sourceText
        sourceLang = handoff.sourceLang
        targetLang = handoff.targetLang
        situation = handoff.context
        situationTitle = storedSituationTitle(for: handoff.context)
        errorMessage = nil

        if let stored = handoff.result, !stored.isEmpty {
            result = stored
            lastRequest = TranslateRequest(
                sourceText: handoff.sourceText,
                sourceLang: handoff.sourceLang.code,
                targetLang: handoff.targetLang.code,
                userContext: handoff.context,
                regionalVariant: handoff.targetLang.regionalVariant ?? ""
            )
        } else {
            result = ""
            lastRequest = nil
        }

        model.handoff = nil
        model.selectedTab = .translate
    }

    private func debouncedTranslate() async {
        guard preferences.autoTranslate else { return }
        // While the microphone is open the text is still moving. The final
        // transcript triggers one translation when recording stops.
        guard dictation.phase == .idle else { return }
        guard !trimmedSource.isEmpty else {
            if !result.isEmpty { result = "" }
            errorMessage = nil
            return
        }

        do {
            try await Task.sleep(for: .milliseconds(800))
        } catch {
            return
        }
        await translateNow()
    }

    private func translateNow(force: Bool = false) async {
        let text = trimmedSource
        guard !text.isEmpty else { return }

        let request = TranslateRequest(
            sourceText: text,
            sourceLang: sourceLang.code,
            targetLang: targetLang.code,
            userContext: situation.trimmingCharacters(in: .whitespacesAndNewlines),
            regionalVariant: targetLang.regionalVariant ?? ""
        )

        if !force, lastRequest == request { return }

        isTranslating = true
        errorMessage = nil
        defer { isTranslating = false }

        do {
            let translation = try await model.api.translate(request)
            lastRequest = request
            withAnimation(.snappy(duration: 0.3)) { result = translation.translation }
            store(translation, request: request)
            if preferences.haptics { Haptics.success() }
        } catch let APIError.banned(status) {
            model.ban = status
            errorMessage = APIError.banned(status).localizedDescription
        } catch let APIError.unauthorized(message) {
            errorMessage = message
            if !model.isDemoSession {
                model.auth.signOut()
                model.didSignOut()
            }
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func store(_ translation: TranslationResult, request: TranslateRequest) {
        let descriptor = FetchDescriptor<TranslationRecord>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let recent = (try? context.fetch(descriptor))?.first
        let continues = recent.map {
            $0.sourceLangCode == request.sourceLang
                && $0.targetLangCode == request.targetLang
                && $0.userContext == request.userContext
                && Date().timeIntervalSince($0.createdAt) < 120
        } ?? false

        if continues, let recent {
            recent.translatedText = translation.translation
            recent.sourceText = translation.sourceText
            recent.createdAt = Date()
            HistorySync.save(recent, context: context, api: model.api)
        } else {
            let record = TranslationRecord(
                translatedText: translation.translation,
                sourceText: translation.sourceText,
                sourceLangCode: translation.sourceLang,
                targetLangCode: translation.targetLang,
                userContext: translation.contextUsed
            )
            context.insert(record)
            HistorySync.save(record, context: context, api: model.api)
        }
    }

    // MARK: Dictation mic

    /// Press and hold to dictate, slide up to lock, release to insert. A quick
    /// tap locks immediately, so the same control also works hands-free.
    ///
    /// The gesture lives on the mic rather than on the bar because the finger
    /// is still down when the bar appears. The composer keeps this view mounted
    /// (it only fades out) so the drag receives its release instead of being
    /// cancelled when the bar takes the row.
    struct DictationMicButton: View {
        let strings: Strings
        let tint: Color
        var onPress: () -> Void
        var onLock: () -> Void
        var onRelease: () -> Void

        @State private var startedAt: Date?
        @State private var isPressed = false
        @State private var lockedDuringGesture = false

        private let lockThreshold: CGFloat = 44
        private let tapWindow: TimeInterval = 0.35

        var body: some View {
            Image(systemName: "mic.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(11)
                .glassEffect(.regular.tint(tint).interactive(), in: .circle)
                .frame(minWidth: 44, minHeight: 44)
                .scaleEffect(isPressed ? 1.12 : 1)
                .animation(.snappy(duration: 0.16), value: isPressed)
                .contentShape(.rect)
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isPressed {
                                isPressed = true
                                startedAt = Date()
                                onPress()
                            }
                            if !lockedDuringGesture, value.translation.height < -lockThreshold {
                                lockedDuringGesture = true
                                onLock()
                            }
                        }
                        .onEnded { value in
                            let duration = Date().timeIntervalSince(startedAt ?? Date())
                            isPressed = false
                            defer {
                                startedAt = nil
                                lockedDuringGesture = false
                            }
                            guard !lockedDuringGesture else { return }
                            if duration < tapWindow, value.translation.height > -lockThreshold {
                                onLock()
                            } else {
                                onRelease()
                            }
                        }
                )
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(strings.dictationStart)
                .accessibilityHint(strings.dictationSlideToLock)
                .accessibilityAction {
                    onPress()
                    onLock()
                }
        }
    }

    // MARK: Dictation

    /// The recognizer should listen in the language being translated from. On
    /// `Auto` there is nothing to read, so the device language is the best guess.
    private var dictationLocale: String {
        sourceLang.isAuto
            ? Locale.current.identifier(.bcp47)
            : sourceLang.speechLocale
    }

    private func startDictation() {
        guard dictation.isAvailable else { return }
        hideKeyboard()
        dictationBase = sourceText
        dictationLocked = false
        translateAfterDictation = false
        dictation.reset()
        dictation.start(locale: dictationLocale)
        DictationActivity.start()
    }

    /// The finger crossed the lock threshold, or the control was tapped. From
    /// here releasing does not stop the recording; only the bar's buttons do.
    private func lockDictation() {
        guard !dictationLocked else { return }
        withAnimation(.snappy(duration: 0.2)) { dictationLocked = true }
        DictationActivity.setLocked(true)
        Haptics.selection()
    }

    private func finishDictation() {
        // A release while the permission sheet is still up has nothing to keep.
        // Lock instead of cancelling: the system interrupted the gesture, and
        // making the person press again after granting access reads as a bug.
        guard dictation.phase != .preparing else {
            lockDictation()
            return
        }
        dictationLocked = false
        translateAfterDictation = preferences.autoTranslate
        DictationActivity.end()
        dictation.stop()
    }

    private func cancelDictation() {
        translateAfterDictation = false
        dictationLocked = false
        DictationActivity.end()
        let original = dictationBase
        dictation.cancel()
        sourceText = original
        dictationBase = ""
    }

    /// Speech arrives in pieces and the field may already hold text. Keep the
    /// original and rebuild from it, so a partial result never eats a sentence.
    private func joiningDictation(base: String, spoken: String) -> String {
        let words = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return base }
        guard !base.isEmpty else { return words }
        if base.hasSuffix(" ") || base.hasSuffix("\n") { return base + words }
        return base + " " + words
    }

    // MARK: Speech

    /// The system voice. No network, no dependency, and it already speaks 119
    /// languages — the same catalogue the translator offers.
    private func speak(_ text: String, as language: Language, _ which: Speaking) {
        guard !text.isEmpty else { return }
        if speaking == which {
            Speech.stop()
            speaking = nil
            return
        }
        speaking = which
        Speech.speak(text, locale: language.speechLocale) {
            if speaking == which { speaking = nil }
        }
    }

    // MARK: Clipboard

    private var clipboardIsEmpty: Bool {
        #if os(iOS)
        UIPasteboard.general.hasStrings == false
        #elseif os(macOS)
        NSPasteboard.general.string(forType: .string)?.isEmpty ?? true
        #else
        true
        #endif
    }

    private func pasteFromClipboard() {
        #if os(iOS)
        if let value = UIPasteboard.general.string { sourceText = value }
        #elseif os(macOS)
        if let value = NSPasteboard.general.string(forType: .string) { sourceText = value }
        #endif
        Haptics.selection()
    }

    private func copyResult() {
        copyToClipboard(result)
        withAnimation { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { copied = false }
        }
    }

    private func copyToClipboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        Haptics.selection()
    }
}

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// One voice for the whole app, so two buttons cannot talk over each other.
///
/// A delegate is the only reliable way to know when an utterance ended:
/// `AVSpeechSynthesizer` has no closure API, and polling `isSpeaking` reports
/// false in the gap before playback starts. The delegate lives as long as the
/// process, which is what it is: one voice.
@MainActor
enum Speech {
    private static let synthesizer = AVSpeechSynthesizer()
    private static let delegate = SpeechDelegate()

    static func speak(_ text: String, locale: String, finished: @escaping () -> Void) {
        synthesizer.stopSpeaking(at: .immediate)

        // The catalogue now covers most of the world, but the system ships
        // voices for far fewer locales. Without a voice for the requested
        // language, `AVSpeechSynthesizer` would read the text with the default
        // voice — the wrong language. Stay silent instead and let the button
        // return to its idle state.
        guard let voice = AVSpeechSynthesisVoice(language: locale) else {
            finished()
            return
        }

        delegate.onFinish = finished
        if synthesizer.delegate !== delegate { synthesizer.delegate = delegate }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    static func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        delegate.onFinish?()
        delegate.onFinish = nil
    }
}

@MainActor
private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onFinish: (() -> Void)?

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            onFinish?()
            onFinish = nil
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            onFinish?()
            onFinish = nil
        }
    }
}

/// Haptics in one place so the pattern is the same everywhere.
@MainActor
enum Haptics {
    static func success() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    static func selection() {
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    static func warning() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }
}
