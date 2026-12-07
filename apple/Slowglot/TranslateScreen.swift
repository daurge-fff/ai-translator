import SwiftUI
import SwiftData
import SlowglotKit

/// The translator.
///
/// Translation is the product, so it gets the whole screen: the source on top and
/// the answer underneath, or side by side when the window is wide. Language
/// switching lives in one bar with the swap control between the two sides, and
/// everything else — paste, copy, share, clear — is in a single row at the
/// bottom that never covers text.
///
/// The only chrome is system: material bars, glass buttons, a `TextEditor` that
/// grows, and the platform's own menus for the language lists.
struct TranslateScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var sourceText = ""
    @State private var result = ""
    @State private var sourceLang: Language = .auto
    @State private var targetLang: Language = .auto
    @State private var situation = ""
    @State private var isTranslating = false
    @State private var errorMessage: String?
    @State private var lastRequest: TranslateRequest?
    @State private var pickingSide: LanguageSide?
    @State private var showingSituation = false
    @State private var copied = false

    private var strings: Strings { model.strings }
    private var isWide: Bool { sizeClass == .regular }

    private enum LanguageSide: String, Identifiable {
        case source, target
        var id: String { rawValue }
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

    var body: some View {
        Group {
            if isWide {
                HStack(spacing: 0) {
                    sourcePane
                    Divider()
                    resultPane
                }
            } else {
                VStack(spacing: 0) {
                    sourcePane
                    Divider()
                    resultPane
                }
            }
        }
        .background(.background)
        .safeAreaInset(edge: .top, spacing: 0) { languageBar }
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .navigationTitle(strings.translate)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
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
                SituationPickerSheet(selection: $situation, strings: strings)
            }
        }
        .onAppear(perform: applyDefaults)
        .onChange(of: model.handoff?.id) { _, _ in restoreHandoff() }
        .onChange(of: model.pendingContext) { _, new in
            if let new, !new.isEmpty {
                situation = new
                model.pendingContext = nil
            }
        }
    }

    // MARK: Language bar

    private var languageBar: some View {
        HStack(spacing: 10) {
            languageButton(side: .source, language: sourceLang)
            swapButton
            languageButton(side: .target, language: targetLang)

            Spacer(minLength: 8)

            situationButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func languageButton(side: LanguageSide, language: Language) -> some View {
        Button {
            pickingSide = side
        } label: {
            HStack(spacing: 6) {
                if !language.flag.isEmpty {
                    Text(language.flag)
                }
                Text(language.isAuto && side == .source ? strings.detectLanguage : language.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .buttonStyle(.chrome)
        .accessibilityLabel(
            side == .source
                ? "\(strings.sourceLanguage): \(language.name)"
                : "\(strings.targetLanguage): \(language.name)"
        )
    }

    /// Between the two languages, where it belongs: one control that swaps the
    /// pair, not a full-width row that reads as a form field.
    private var swapButton: some View {
        Button {
            let previousSource = sourceLang
            withAnimation(.snappy) {
                sourceLang = targetLang
                targetLang = previousSource.isAuto ? (Language.named("en-US") ?? targetLang) : previousSource
            }
            Haptics.selection()
        } label: {
            Image(systemName: "arrow.left.arrow.right")
                .font(.footnote.weight(.semibold))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.chrome)
        .accessibilityLabel(strings.swapLanguages)
    }

    private var situationButton: some View {
        Button {
            showingSituation = true
        } label: {
            Image(systemName: situation.isEmpty ? "text.book.closed" : "text.book.closed.fill")
                .font(.footnote.weight(.semibold))
                .frame(width: 28, height: 28)
                .overlay(alignment: .topTrailing) {
                    if !situation.isEmpty {
                        Circle().fill(.tint).frame(width: 6, height: 6).offset(x: 2, y: -2)
                    }
                }
        }
        .buttonStyle(.chrome)
        .accessibilityLabel(strings.situation)
    }

    // MARK: Panes

    private var sourcePane: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $sourceText)
                .font(.title3)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                #if os(iOS)
                .textInputAutocapitalization(.sentences)
                #endif
                .accessibilityLabel(strings.sourcePlaceholder)

            if sourceText.isEmpty {
                Text(strings.sourcePlaceholder)
                    .font(.title3)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 17)
                    .padding(.vertical, 16)
                    .allowsHitTesting(false)
            }

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultPane: some View {
        ZStack(alignment: .topLeading) {
            ScrollView {
                if let errorMessage {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.callout)
                        Button(strings.retry) {
                            Task { await translateNow(force: true) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 17)
                    .padding(.vertical, 16)
                } else if result.isEmpty {
                    Text(strings.translationPlaceholder)
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 17)
                        .padding(.vertical, 16)
                } else {
                    Text(result)
                        .font(.title3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 17)
                        .padding(.vertical, 16)
                }
            }
            .scrollDismissesKeyboard(.interactively)

            if isTranslating {
                VStack {
                    Spacer()
                    ProgressView()
                        .controlSize(.regular)
                        .padding(.bottom, 20)
                }
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary.opacity(0.25))
        .animation(.default, value: isTranslating)
    }

    // MARK: Action bar

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button {
                pasteFromClipboard()
            } label: {
                Label(strings.pasteAction, systemImage: "doc.on.clipboard")
            }
            .disabled(sourceText.isEmpty && clipboardIsEmpty)

            Button(role: .destructive) {
                withAnimation {
                    sourceText = ""
                    result = ""
                    errorMessage = nil
                    lastRequest = nil
                }
            } label: {
                Label(strings.clearAction, systemImage: "xmark.circle")
            }
            .disabled(sourceText.isEmpty && result.isEmpty)

            Spacer(minLength: 0)

            if !result.isEmpty {
                Button {
                    copyResult()
                } label: {
                    Label(copied ? strings.savedToHistory : strings.copyAction,
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .labelStyle(.iconOnly)
                .help(strings.copyAction)

                ShareLink(item: result) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel(strings.shareAction)
            }

            if !preferences.autoTranslate {
                Button {
                    Task { await translateNow(force: true) }
                } label: {
                    if isTranslating {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(strings.translateAction)
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isTranslating)
            }
        }
        .buttonStyle(.chrome)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: Behaviour

    private func applyDefaults() {
        if sourceLang.isAuto && targetLang.isAuto {
            let pair = model.defaultPair
            sourceLang = pair.source
            targetLang = pair.target
        }
        restoreHandoff()
    }

    /// A history row already has its answer. Showing it costs nothing, and the
    /// request is recorded as answered so the debounce does not spend again.
    private func restoreHandoff() {
        guard let handoff = model.handoff else { return }
        sourceText = handoff.sourceText
        sourceLang = handoff.sourceLang
        targetLang = handoff.targetLang
        situation = handoff.context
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

    /// 800 ms after the last change, and only when the app is set to translate
    /// while typing. A cancelled `task` is the cancellation: `Task.sleep` throws.
    private func debouncedTranslate() async {
        guard preferences.autoTranslate else { return }
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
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
        let text = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let request = TranslateRequest(
            sourceText: text,
            sourceLang: sourceLang.code,
            targetLang: targetLang.code,
            userContext: situation.trimmingCharacters(in: .whitespacesAndNewlines),
            regionalVariant: targetLang.regionalVariant ?? ""
        )

        // Identical request already answered: nothing to spend.
        if !force, lastRequest == request, !result.isEmpty { return }
        if lastRequest == request, !force { return }

        isTranslating = true
        errorMessage = nil
        defer { isTranslating = false }

        do {
            let translation = try await model.api.translate(request)
            lastRequest = request
            withAnimation(.default) { result = translation.translation }
            store(translation, request: request)
            if preferences.haptics { Haptics.success() }
        } catch let APIError.banned(status) {
            model.ban = status
            errorMessage = APIError.banned(status).localizedDescription
        } catch let APIError.unauthorized(message) {
            errorMessage = message
            // A demo session has no account to end; a real one does.
            if !model.isDemoSession {
                model.auth.signOut()
                model.didSignOut()
            }
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// One history row per finished translation, written locally first and
    /// pushed to the account in the background.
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
        #if os(iOS)
        UIPasteboard.general.string = result
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
        #endif
        withAnimation { copied = true }
        Haptics.selection()
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { copied = false }
        }
    }
}

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Haptics in one place so the pattern is the same everywhere. No-op where the
/// platform has no taptic engine.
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
}
