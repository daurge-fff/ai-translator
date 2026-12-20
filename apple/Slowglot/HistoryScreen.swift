import SwiftUI
import SwiftData
import SlowglotKit

/// History: the system list, swipe to delete, multi-select, search, and
/// `ContentUnavailableView` when there is nothing to show.
struct HistoryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context

    @Query(sort: \TranslationRecord.createdAt, order: .reverse) private var records: [TranslationRecord]

    @State private var query = ""
    @State private var selection = Set<PersistentIdentifier>()
    @State private var isSelecting = false
    @State private var showingDeleteAll = false
    @State private var showingDeleteSelected = false
    @State private var didSync = false
    @State private var isSyncing = true

    private var strings: Strings { model.strings }

    /// "3 selected" while selecting, which says more than a bare number.
    private var selectedTitle: String {
        selection.isEmpty ? strings.history : "\(selection.count) \(strings.selected)"
    }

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
            if records.isEmpty && isSyncing {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if records.isEmpty {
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
        .navigationTitle(isSelecting ? selectedTitle : strings.history)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        .navigationBarBackButtonHidden(isSelecting)
        #endif
        .searchable(text: $query, prompt: strings.searchHistory)
        .toolbar { toolbar }
        .confirmationDialog(strings.deleteAllTitle, isPresented: $showingDeleteAll, titleVisibility: .visible) {
            Button(strings.deleteAll, role: .destructive) { deleteAll() }
            Button(strings.cancel, role: .cancel) {}
        } message: {
            Text(strings.deleteAllMessage)
        }
        .confirmationDialog(strings.deleteSelectedTitle, isPresented: $showingDeleteSelected, titleVisibility: .visible) {
            Button(strings.deleteSelected, role: .destructive) { deleteSelected() }
            Button(strings.cancel, role: .cancel) {}
        }
        .task {
            // The account's history is pulled once per appearance of the screen,
            // then left to the local store.
            guard !didSync else {
                isSyncing = false
                return
            }
            didSync = true
            defer { isSyncing = false }
            await HistorySync.pull(into: context, api: model.api)
            await HistorySync.retryPending(context: context, api: model.api)
        }
    }

    // MARK: List

    private var list: some View {
        List(selection: $selection) {
            ForEach(grouped, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.items) { record in
                        row(record)
                    }
                }
            }
        }
        .slowglotListChrome()
        .tabBarContentInset()
        #if os(iOS)
        .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
        #endif
    }

    @ViewBuilder
    private func row(_ record: TranslationRecord) -> some View {
        if isSelecting {
            // A plain row in selection mode: the system draws the checkmark and
            // handles the tap, so nothing is highlighted after the finger lifts.
            HistoryRow(record: record, strings: strings, showsTime: true)
                .tag(record.persistentModelID)
        } else {
            Button {
                open(record)
            } label: {
                HistoryRow(record: record, strings: strings, showsTime: true)
            }
            // `.plain` keeps the row from lighting up and staying lit after a
            // long press; the context menu gets its own preview for free.
            .buttonStyle(.plain)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    HistorySync.delete([record], context: context, api: model.api)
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
                    HistorySync.delete([record], context: context, api: model.api)
                } label: {
                    Label(strings.delete, systemImage: "trash")
                }
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            if isSelecting {
                Button(strings.doneSelecting) {
                    withAnimation {
                        isSelecting = false
                        selection.removeAll()
                    }
                }
            } else {
                Menu {
                    Button {
                        withAnimation { isSelecting = true }
                    } label: {
                        Label(strings.select, systemImage: "checkmark.circle")
                    }
                    Divider()
                    Button(role: .destructive) {
                        showingDeleteAll = true
                    } label: {
                        Label(strings.deleteAll, systemImage: "trash")
                    }
                } label: {
                    Label(strings.select, systemImage: "ellipsis.circle")
                }
                .disabled(records.isEmpty)
            }
        }

        if isSelecting {
            // Leading, at the top, where the back button was. Deleting is the
            // reason selection mode exists, so it owns the first slot rather than
            // a bar at the bottom of the screen.
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .destructive) {
                    showingDeleteSelected = true
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(selection.isEmpty)
                .accessibilityLabel(strings.deleteSelected)
            }
        }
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

    private func deleteSelected() {
        let chosen = records.filter { selection.contains($0.persistentModelID) }
        withAnimation {
            HistorySync.delete(chosen, context: context, api: model.api)
            selection.removeAll()
            isSelecting = false
        }
    }

    private func deleteAll() {
        withAnimation {
            HistorySync.clear(context: context, api: model.api)
            selection.removeAll()
        }
    }

    private func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        Haptics.selection()
    }

    private func title(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return strings.today }
        if calendar.isDateInYesterday(day) { return strings.yesterday }
        return day.formatted(
            .dateTime.weekday(.wide).day().month(.wide)
                .locale(Locale(identifier: strings.code))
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
    let strings: Strings
    var showsTime: Bool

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
                Text(record.sourceLanguage.displayName)
                Image(systemName: "arrow.right")
                    .font(.caption2)
                if !record.targetLanguage.flag.isEmpty { Text(record.targetLanguage.flag) }
                Text(record.targetLanguage.displayName)
                Spacer(minLength: 8)
                if showsTime {
                    Text(record.createdAt, format: .dateTime.hour().minute())
                        .monospacedDigit()
                }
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
