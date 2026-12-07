import SwiftUI
import SwiftData
import SlowglotKit

/// History: the system list, swipe to delete, search, and `ContentUnavailableView`
/// when there is nothing to show — including "nothing matches" for a search.
struct HistoryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.modelContext) private var context

    @Query(sort: \TranslationRecord.createdAt, order: .reverse) private var records: [TranslationRecord]

    @State private var query = ""
    @State private var showingDeleteAll = false

    private var strings: Strings { preferences.strings }

    private var filtered: [TranslationRecord] {
        records.filter { $0.matches(query) }
    }

    /// Grouped by day with a relative heading, which is what makes a long list
    /// readable without a custom header view.
    private var grouped: [(title: String, items: [TranslationRecord])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: filtered) { record -> Date in
            calendar.startOfDay(for: record.createdAt)
        }
        return groups
            .sorted { $0.key > $1.key }
            .map { (title(for: $0.key), $0.value) }
    }

    var body: some View {
        Group {
            if records.isEmpty {
                ContentUnavailableView {
                    Label(strings.historyEmptyTitle, systemImage: "clock.badge.questionmark")
                } description: {
                    Text(strings.historyEmptyDescription)
                }
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                list
            }
        }
        .navigationTitle(strings.history)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .searchable(text: $query, prompt: strings.searchHistory)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(role: .destructive) {
                    showingDeleteAll = true
                } label: {
                    Label(strings.deleteAll, systemImage: "trash")
                }
                .disabled(records.isEmpty)
            }
        }
        .confirmationDialog(strings.deleteAllTitle, isPresented: $showingDeleteAll, titleVisibility: .visible) {
            Button(strings.deleteAll, role: .destructive) { deleteAll() }
            Button(strings.cancel, role: .cancel) {}
        } message: {
            Text(strings.deleteAllMessage)
        }
    }

    private var list: some View {
        List {
            ForEach(grouped, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.items) { record in
                        Button {
                            open(record)
                        } label: {
                            HistoryRow(record: record)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                delete(record)
                            } label: {
                                Label(strings.delete, systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button {
                                open(record)
                            } label: {
                                Label(strings.translateAction, systemImage: "arrow.uturn.backward")
                            }
                            Button {
                                copy(record.translatedText)
                            } label: {
                                Label(strings.copyAction, systemImage: "doc.on.doc")
                            }
                            Divider()
                            Button(role: .destructive) {
                                delete(record)
                            } label: {
                                Label(strings.delete, systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .slowglotListChrome()
    }

    // MARK: Actions

    /// Hands the row to the translator with its stored answer, so reopening a
    /// history entry costs no request.
    private func open(_ record: TranslationRecord) {
        model.handoff = TranslateHandoff(
            sourceText: record.sourceText,
            sourceLang: record.sourceLanguage,
            targetLang: record.targetLanguage,
            context: record.userContext,
            result: record.translatedText
        )
        model.selectedTab = .translate
    }

    private func delete(_ record: TranslationRecord) {
        withAnimation {
            context.delete(record)
            try? context.save()
        }
    }

    private func deleteAll() {
        withAnimation {
            for record in records { context.delete(record) }
            try? context.save()
        }
    }

    private func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private func title(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return strings.today }
        if calendar.isDateInYesterday(day) { return strings.yesterday }
        // `environment(\.locale)` does not reach a `Date.formatted` with an
        // explicit style, so the locale is attached to the style itself.
        return day.formatted(
            .dateTime.weekday(.wide).day().month(.wide)
                .locale(preferences.interfaceLanguage.locale)
        )
    }
}

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// One history entry: the translation first (it is what the user came back for),
/// the source text beneath, then the language pair.
private struct HistoryRow: View {
    let record: TranslationRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.translatedText)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)

            Text(record.sourceText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 4) {
                if !record.sourceLanguage.flag.isEmpty { Text(record.sourceLanguage.flag) }
                Text(record.sourceLanguage.name)
                Image(systemName: "arrow.right")
                    .font(.caption2)
                if !record.targetLanguage.flag.isEmpty { Text(record.targetLanguage.flag) }
                Text(record.targetLanguage.name)
                Spacer(minLength: 8)
                Text(record.createdAt, format: .dateTime.hour().minute())
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
