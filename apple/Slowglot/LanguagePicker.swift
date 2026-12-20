import SwiftUI
import SwiftData
import SlowglotKit

/// Picks a language. A searchable `List` with the flag, the English name and the
/// native name — the system list, not a custom grid.
struct LanguagePicker: View {
    @Binding var selection: Language
    var includeAuto: Bool = false
    let strings: Strings

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    @ScaledMetric(relativeTo: .title3) private var flagColumn: CGFloat = 28

    private var languages: [Language] {
        Language.all
            .filter { includeAuto || !$0.isAuto }
            .filter { $0.matches(query) }
    }

    var body: some View {
        List(languages) { language in
            Button {
                selection = language
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Text(language.flag.isEmpty ? " " : language.flag)
                        .font(.title3)
                        .frame(width: flagColumn)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(language.isAuto ? strings.detectLanguage : language.displayName)
                            .foregroundStyle(.primary)
                        if !language.isAuto, language.nativeDisplayName != language.displayName {
                            Text(language.nativeDisplayName)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 0)

                    if language == selection {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .slowglotListChrome()
        .navigationTitle(strings.chooseLanguage)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(text: $query, prompt: strings.searchLanguages)
        .overlay {
            if languages.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(strings.close) { dismiss() }
            }
        }
    }
}

/// Picks a saved situation, or writes one inline. `.presentationDetents` makes
/// it a half sheet on iPhone that can be pulled to full height.
struct SituationPickerSheet: View {
    @Binding var selection: String
    @Binding var title: String
    let strings: Strings

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \ContextTemplate.createdAt, order: .reverse) private var templates: [ContextTemplate]
    @State private var draft = ""

    private var ordered: [ContextTemplate] {
        templates.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.createdAt > rhs.createdAt
        }
    }

    var body: some View {
        List {
            Section {
                TextField(text: $draft, prompt: Text(strings.situationPlaceholder), axis: .vertical) {
                    EmptyView()
                }
                .labelsHidden()
                .lineLimit(3...10)
                .onAppear { draft = selection }
            } header: {
                Text(strings.situation)
            }

            if !ordered.isEmpty {
                Section(strings.myContexts) {
                    ForEach(ordered) { template in
                        Button {
                            draft = template.situation
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.title)
                                    .foregroundStyle(.primary)
                                Text(template.situation)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .slowglotListChrome()
        .navigationTitle(strings.situation)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(strings.cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(strings.done) {
                    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    let matched = ordered.first { $0.situation == text }?.title
                    let previousText = selection
                    let previousTitle = title
                    selection = text
                    // A saved situation keeps its title for the chip; free text
                    // has no title and shows as itself. If the sheet was merely
                    // opened and closed, keep whatever title it already had.
                    if let matched, !matched.isEmpty {
                        title = matched
                        SituationTitles.remember(matched, for: text)
                    } else if text != previousText {
                        title = ""
                    } else {
                        title = previousTitle
                    }
                    dismiss()
                }
            }
        }
    }
}
