import SwiftUI
import SwiftData
import SlowglotKit

/// Situations. Server presets are read-only and come from `/api/config`; the
/// user's own are SwiftData rows. Both live in one list because to the user they
/// are the same thing.
struct ContextsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context

    @Query(sort: \ContextTemplate.createdAt, order: .reverse)
    private var templates: [ContextTemplate]

    @State private var presets: [AppConfig.Preset] = []
    @State private var isLoadingPresets = true
    @State private var presetsError: String?
    @State private var editing: ContextTemplate?
    @State private var creating = false

    private var strings: Strings { model.strings }

    /// Pinned situations first, then newest — the same order the list shows.
    private var orderedTemplates: [ContextTemplate] {
        templates.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.createdAt > rhs.createdAt
        }
    }

    var body: some View {
        Group {
            if isLoadingPresets && presets.isEmpty && templates.isEmpty {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if presets.isEmpty && templates.isEmpty {
                if let presetsError {
                    ContentUnavailableView {
                        Label(strings.error, systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(presetsError)
                    } actions: {
                        Button(strings.retry) {
                            Task { await loadPresets(force: true) }
                        }
                        .buttonStyle(.glassProminent)
                    }
                } else {
                    ContentUnavailableView {
                        Label(strings.contextsEmptyTitle, systemImage: "text.book.closed")
                    } description: {
                        Text(strings.contextsEmptyDescription)
                    } actions: {
                        Button(strings.newContext) { creating = true }
                            .buttonStyle(.glassProminent)
                    }
                }
            } else {
                list
            }
        }
        .navigationTitle(strings.contexts)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    creating = true
                } label: {
                    Label(strings.newContext, systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { template in
            NavigationStack {
                ContextEditor(template: template, strings: strings)
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                ContextEditor(template: nil, strings: strings)
            }
        }
        .task { await loadPresets() }
    }

    private var list: some View {
        List {
            if !presets.isEmpty {
                Section(strings.presets) {
                    ForEach(presets) { preset in
                        Button {
                            use(preset.title, preset.context)
                        } label: {
                            ContextRow(
                                title: preset.title,
                                subtitle: preset.context,
                                pinned: false,
                                isPreset: true
                            )
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button {
                                use(preset.title, preset.context)
                            } label: {
                                Label(strings.use, systemImage: "arrow.turn.down.right")
                            }
                            .tint(.accentColor)
                        }
                    }
                }
            }

            if !templates.isEmpty {
                Section(strings.myContexts) {
                    ForEach(orderedTemplates) { template in
                        Button {
                            use(template.title, template.situation)
                        } label: {
                            ContextRow(
                                title: template.title,
                                subtitle: template.situation,
                                pinned: template.isPinned,
                                isPreset: false
                            )
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading) {
                            Button {
                                togglePin(template)
                            } label: {
                                Label(
                                    template.isPinned ? strings.unpin : strings.pin,
                                    systemImage: template.isPinned ? "pin.slash" : "pin"
                                )
                            }
                            .tint(.orange)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                delete(template)
                            } label: {
                                Label(strings.delete, systemImage: "trash")
                            }
                            Button {
                                editing = template
                            } label: {
                                Label(strings.editContext, systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                        .contextMenu {
                            Button {
                                editing = template
                            } label: {
                                Label(strings.editContext, systemImage: "pencil")
                            }
                            Button {
                                togglePin(template)
                            } label: {
                                Label(
                                    template.isPinned ? strings.unpin : strings.pin,
                                    systemImage: template.isPinned ? "pin.slash" : "pin"
                                )
                            }
                            Divider()
                            Button(role: .destructive) {
                                delete(template)
                            } label: {
                                Label(strings.delete, systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .slowglotListChrome()
        .tabBarContentInset()
    }

    // MARK: Actions

    private func loadPresets(force: Bool = false) async {
        if !force, !presets.isEmpty { isLoadingPresets = false; return }
        isLoadingPresets = true
        defer { isLoadingPresets = false }
        do {
            let config = try await model.api.config()
            presets = config.presetContexts
            presetsError = nil
        } catch {
            presetsError = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }

    /// Applies the situation and jumps to the translator.
    private func use(_ title: String, _ text: String) {
        SituationTitles.remember(title, for: text)
        model.pendingContext = SituationHandoff(title: title, text: text)
        model.selectedTab = .translate
        Haptics.selection()
    }

    private func togglePin(_ template: ContextTemplate) {
        withAnimation { template.isPinned.toggle() }
        try? context.save()
    }

    private func delete(_ template: ContextTemplate) {
        withAnimation {
            context.delete(template)
            try? context.save()
        }
    }
}

/// One situation row. Kept out of the list body so the swipe and context menu
/// wrap a view that does not change identity between render passes.
private struct ContextRow: View {
    let title: String
    let subtitle: String
    let pinned: Bool
    let isPreset: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: isPreset ? "text.quote" : "text.book.closed.fill")
                .foregroundStyle(isPreset ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    if pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
    }
}

/// Create or edit a situation. A `Form`, so it looks like every other editing
/// sheet on the platform.
struct ContextEditor: View {
    let template: ContextTemplate?
    let strings: Strings

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var title = ""
    @State private var situation = ""

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && !situation.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        Form {
            Section {
                TextField(text: $title, prompt: Text(strings.contextTitlePlaceholder)) { EmptyView() }
                    .labelsHidden()
                TextField(text: $situation, prompt: Text(strings.contextSituationPlaceholder), axis: .vertical) {
                    EmptyView()
                }
                .labelsHidden()
                .lineLimit(3...12)
            } header: {
                Text(strings.contextTitle)
            } footer: {
                Text(strings.contextSituationPlaceholder)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(template == nil ? strings.newContext : strings.editContext)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(strings.cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(strings.save) { save() }
                    .disabled(!canSave)
            }
        }
        .onAppear {
            if let template {
                title = template.title
                situation = template.situation
            }
        }
    }

    private func save() {
        if let template {
            template.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            template.situation = situation.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            context.insert(ContextTemplate(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                situation: situation.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
        try? context.save()
        dismiss()
    }
}
