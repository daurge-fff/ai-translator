import SwiftUI
import SwiftData
import SlowglotKit

/// Situations. Server presets are read-only and come from `/api/config`; the
/// user's own are SwiftData rows. Both live in one list because to the user they
/// are the same thing.
struct ContextsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.modelContext) private var context

    @Query(sort: \ContextTemplate.createdAt, order: .reverse)
    private var templates: [ContextTemplate]

    /// Pinned situations first, then newest — the same order the list shows.
    private var orderedTemplates: [ContextTemplate] {
        templates.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.createdAt > rhs.createdAt
        }
    }

    @State private var presets: [AppConfig.Preset] = []
    @State private var editing: ContextTemplate?
    @State private var creating = false

    private var strings: Strings { preferences.strings }

    var body: some View {
        Group {
            if presets.isEmpty && templates.isEmpty {
                ContentUnavailableView {
                    Label(strings.contextsEmptyTitle, systemImage: "text.book.closed")
                } description: {
                    Text(strings.contextsEmptyDescription)
                } actions: {
                    Button(strings.newContext) { creating = true }
                        .buttonStyle(.glassProminent)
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
                ContextEditor(template: template)
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                ContextEditor(template: nil)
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
                            use(preset.context)
                        } label: {
                            row(
                                title: preset.title,
                                subtitle: preset.context,
                                pinned: false,
                                isPreset: true
                            )
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button {
                                use(preset.context)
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
                            use(template.situation)
                        } label: {
                            row(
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
    }

    private func row(title: String, subtitle: String, pinned: Bool, isPreset: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: isPreset ? "sparkles" : "text.book.closed.fill")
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

    // MARK: Actions

    private func loadPresets() async {
        guard presets.isEmpty else { return }
        if let config = try? await model.api.config() {
            presets = config.presetContexts
        }
    }

    /// Applies the situation and jumps to the translator.
    private func use(_ situation: String) {
        model.pendingContext = situation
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

/// Create or edit a situation. A `Form`, so it looks like every other editing
/// sheet on the platform.
struct ContextEditor: View {
    let template: ContextTemplate?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(Preferences.self) private var preferences

    @State private var title = ""
    @State private var situation = ""

    private var strings: Strings { preferences.strings }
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
