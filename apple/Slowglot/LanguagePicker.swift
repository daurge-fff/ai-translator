import SwiftUI
import SwiftData
import SlowglotKit

/// Picks a language. A searchable `List` with the flag, the English name and the
/// native name — the system list, not a custom grid.
struct LanguagePicker: View {
    @Binding var selection: Language
    var includeAuto: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(Preferences.self) private var preferences
    @State private var query = ""

    private var strings: Strings { preferences.strings }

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
                        .frame(width: 28)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(language.isAuto ? strings.detectLanguage : language.name)
                            .foregroundStyle(.primary)
                        if !language.isAuto, language.nativeName != language.name {
                            Text(language.nativeName)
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
        .listStyle(.plain)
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

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(Preferences.self) private var preferences
    @Query(sort: \ContextTemplate.createdAt, order: .reverse) private var templates: [ContextTemplate]
    @State private var draft = ""

    private var strings: Strings { preferences.strings }

    var body: some View {
        List {
            Section {
                TextField(text: $draft, prompt: Text(strings.situationPlaceholder), axis: .vertical) {
                    EmptyView()
                }
                .labelsHidden()
                .lineLimit(2...8)
                    .onAppear { draft = selection }
            } header: {
                Text(strings.situation)
            }

            if !templates.isEmpty {
                Section(strings.myContexts) {
                    ForEach(templates) { template in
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
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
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
                    selection = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    dismiss()
                }
            }
        }
    }
}
