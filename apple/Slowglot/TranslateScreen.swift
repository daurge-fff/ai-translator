import SwiftUI
import SwiftData
import SlowglotKit

/// The translator.
///
/// A `Form`, so the sections, insets and separators are the platform's. Both
/// text fields are `TextField(axis: .vertical)`: on iOS they grow with the
/// content and support `submitLabel`, and on macOS the same code gives a normal
/// text view — no `TextEditor` branch per platform.
struct TranslateScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.modelContext) private var context

    @State private var sourceText = ""
    @State private var result = ""
    @State private var sourceLang: Language = .auto
    @State private var targetLang: Language = .auto
    @State private var situation = ""
    @State private var isTranslating = false
    @State private var errorMessage: String?
    @State private var lastRequest: TranslateRequest?
    @State private var showingSituationSheet = false
    @State private var copiedAt: Date?

    private var strings: Strings { preferences.strings }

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
        Form {
            languageSection
            sourceSection
            situationSection
            resultSection
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(strings.translate)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar { toolbarContent }
        .safeAreaInset(edge: .bottom, spacing: 0) { translateBar }
        .task(id: signature) { await debouncedTranslate() }
        .sheet(isPresented: $showingSituationSheet) {
            NavigationStack {
                SituationPickerSheet(selection: $situation)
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

    // MARK: Sections

    private var languageSection: some View {
        Section {
            LanguageRow(title: strings.sourceLanguage, selection: $sourceLang, includeAuto: true)

            LanguageRow(title: strings.targetLanguage, selection: $targetLang, includeAuto: false)

            Button {
                swap(&sourceLang, &targetLang)
                if sourceLang.isAuto { sourceLang = .named("en-US") ?? sourceLang }
                Haptics.selection()
            } label: {
                Label(strings.swapLanguages, systemImage: "arrow.up.arrow.down")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(sourceLang.isAuto)
        }
    }

    private var sourceSection: some View {
        Section {
            // `prompt:` instead of a label: on macOS a `Form` row puts the
            // label in a leading column and the value on the right, which reads
            // as a form field rather than a writing area.
            TextField(text: $sourceText, prompt: Text(strings.sourcePlaceholder), axis: .vertical) {
                EmptyView()
            }
            .labelsHidden()
            .lineLimit(3...10)
                #if os(iOS)
                .textInputAutocapitalization(.sentences)
                #endif
                .font(.body)
        } header: {
            HStack {
                Text(strings.sourceTextLabel)
                Spacer()
                Text(sourceText.count.formatted())
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
    }

    private var situationSection: some View {
        Section {
            Button {
                showingSituationSheet = true
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "text.book.closed")
                        .foregroundStyle(.tint)
                    if situation.isEmpty {
                        Text(strings.situationPlaceholder)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    } else {
                        Text(situation)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        } header: {
            Text(strings.situation)
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        Section {
            if let errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.callout)
                    Button(strings.retry) {
                        Task { await translateNow() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if result.isEmpty {
                Text(strings.translationPlaceholder)
                    .foregroundStyle(.tertiary)
            } else {
                Text(result)
                    .textSelection(.enabled)
                    .font(.body)
            }
        } header: {
            HStack {
                Text(strings.resultLabel)
                Spacer()
                if isTranslating {
                    ProgressView().controlSize(.mini)
                }
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if !result.isEmpty {
                Button {
                    copy()
                } label: {
                    Label(strings.copyAction, systemImage: copiedAt == nil ? "doc.on.doc" : "checkmark")
                        .contentTransition(.symbolEffect(.replace))
                }
                .help(strings.copyAction)

                ShareLink(item: result) {
                    Label(strings.shareAction, systemImage: "square.and.arrow.up")
                }
                .help(strings.shareAction)
            }

            if !sourceText.isEmpty {
                Button(role: .destructive) {
                    sourceText = ""
                    result = ""
                    errorMessage = nil
                } label: {
                    Label(strings.clearAction, systemImage: "xmark.circle")
                }
                .help(strings.clearAction)
            }
        }

        ToolbarItem(placement: .cancellationAction) {
            Button {
                pasteFromClipboard()
            } label: {
                Label(strings.pasteAction, systemImage: "doc.on.clipboard")
            }
            .help(strings.pasteAction)
        }
    }

    /// The primary action sits in a safe-area inset above the tab bar: it is
    /// always reachable, and it costs no screen space when the form scrolls.
    @ViewBuilder
    private var translateBar: some View {
        if !preferences.autoTranslate {
            VStack(spacing: 0) {
                Divider()
                Button {
                    Task { await translateNow() }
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
                .padding(.horizontal)
                .padding(.vertical, 10)
                .disabled(sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isTranslating)
            }
            .background(.bar)
        }
    }

    // MARK: Behaviour

    private func applyDefaults() {
        if case .auto = sourceLang, case .auto = targetLang {
            let pair = model.defaultPair
            sourceLang = pair.source
            targetLang = pair.target
        }
        restoreHandoff()
    }

    private func restoreHandoff() {
        guard let handoff = model.handoff else { return }
        sourceText = handoff.sourceText
        sourceLang = handoff.sourceLang
        targetLang = handoff.targetLang
        situation = handoff.context
        result = handoff.result ?? ""
        errorMessage = nil
        model.handoff = nil
        model.selectedTab = .translate
    }

    /// 800 ms after the last change, and only when the app is set to translate
    /// while typing. A cancelled `task` is the cancellation: `Task.sleep` throws.
    private func debouncedTranslate() async {
        guard preferences.autoTranslate else { return }
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            result = ""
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

    private func translateNow() async {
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
        if lastRequest == request, !result.isEmpty { return }

        isTranslating = true
        errorMessage = nil
        defer { isTranslating = false }

        do {
            let translation = try await model.api.translate(request)
            lastRequest = request
            withAnimation(.default) { result = translation.translation }
            save(translation, request: request)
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
            errorMessage = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    /// One history row per finished translation. `groupID` is carried over while
    /// the same text keeps being re-translated after a small edit, so the
    /// history does not fill with near-identical rows.
    private func save(_ translation: TranslationResult, request: TranslateRequest) {
        let descriptor = FetchDescriptor<TranslationRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let recent = (try? context.fetch(descriptor))?.first
        let sameDraft = recent.map {
            $0.sourceLangCode == request.sourceLang
                && $0.targetLangCode == request.targetLang
                && $0.userContext == request.userContext
                && Date().timeIntervalSince($0.createdAt) < 120
        } ?? false

        if sameDraft, let recent {
            recent.translatedText = translation.translation
            recent.sourceText = translation.sourceText
            recent.createdAt = Date()
        } else {
            context.insert(TranslationRecord(
                translatedText: translation.translation,
                sourceText: translation.sourceText,
                sourceLangCode: translation.sourceLang,
                targetLangCode: translation.targetLang,
                userContext: translation.contextUsed
            ))
        }
        try? context.save()
    }

    // MARK: Clipboard

    private func pasteFromClipboard() {
        #if os(iOS)
        sourceText = UIPasteboard.general.string ?? sourceText
        #elseif os(macOS)
        sourceText = NSPasteboard.general.string(forType: .string) ?? sourceText
        #endif
    }

    private func copy() {
        #if os(iOS)
        UIPasteboard.general.string = result
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
        #endif
        withAnimation { copiedAt = Date() }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { copiedAt = nil }
        }
    }
}

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// A row that opens the language list as a sheet.
private struct LanguageRow: View {
    let title: String
    @Binding var selection: Language
    var includeAuto: Bool

    @Environment(Preferences.self) private var preferences
    @State private var showingPicker = false

    var body: some View {
        Button {
            showingPicker = true
        } label: {
            LabeledContent(title) {
                HStack(spacing: 6) {
                    if !selection.flag.isEmpty { Text(selection.flag) }
                    Text(selection.name)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingPicker) {
            NavigationStack {
                LanguagePicker(selection: $selection, includeAuto: includeAuto)
            }
        }
    }
}

/// Haptics in one place so the pattern is the same everywhere.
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
