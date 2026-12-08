import Foundation
import SwiftData

/// One saved translation. SwiftData rather than Core Data or a hand-rolled
/// SQLite wrapper: the same model works on iOS and macOS, and the list view gets
/// `@Query` for free, so a new row appears without a manual reload.
@Model
public final class TranslationRecord {
    /// The translation as the server returned it.
    public var translatedText: String = ""
    public var sourceText: String = ""
    /// Stable identity shared with the server, so both sides name the same row.
    ///
    /// Optional on purpose. A required attribute added to an existing store is a
    /// migration that SwiftData cannot infer, and the container fails to open —
    /// which is what crashed the history screen on builds before this one. An
    /// optional attribute is added silently, and the getter below fills it in.
    public var id: UUID?
    /// `Auto`, `ru`, `en-US`, …
    public var sourceLangCode: String = ""
    public var targetLangCode: String = ""
    /// The situation the user described, kept so "translate again" is faithful.
    public var userContext: String = ""
    public var createdAt: Date = Date()
    /// Groups translations requested in one debounced burst, so the history
    /// shows one entry per finished thought instead of one per keystroke.
    public var groupID: UUID?
    /// Whether the server has this row. A translation made offline is saved
    /// locally first and synced later. Optional for the same migration reason.
    public var isSynced: Bool?

    public init(
        id: UUID = UUID(),
        translatedText: String,
        sourceText: String,
        sourceLangCode: String,
        targetLangCode: String,
        userContext: String = "",
        createdAt: Date = Date(),
        groupID: UUID = UUID(),
        isSynced: Bool = false
    ) {
        self.id = id
        self.translatedText = translatedText
        self.sourceText = sourceText
        self.sourceLangCode = sourceLangCode
        self.targetLangCode = targetLangCode
        self.userContext = userContext
        self.createdAt = createdAt
        self.groupID = groupID
        self.isSynced = isSynced
    }

    // MARK: Stable identity

    /// The identity used everywhere else. Rows written before `id` existed have
    /// none, so one is assigned the first time they are read and saved back.
    public var identity: UUID {
        if let id { return id }
        let fresh = UUID()
        id = fresh
        return fresh
    }

    public var synced: Bool {
        get { isSynced ?? false }
        set { isSynced = newValue }
    }

    /// Rebuilds a row the server already has, so a second device shows the same
    /// entry instead of a copy of it.
    public static func from(_ entry: HistoryEntry) -> TranslationRecord {
        TranslationRecord(
            id: UUID(uuidString: entry.id) ?? UUID(),
            translatedText: entry.translatedText,
            sourceText: entry.sourceText,
            sourceLangCode: entry.sourceLang,
            targetLangCode: entry.targetLang,
            userContext: entry.userContext,
            createdAt: ISODate.parse(entry.createdAt) ?? Date(),
            isSynced: true
        )
    }

    /// Resolved languages, falling back to whatever was stored when the code is
    /// no longer in the catalogue.
    public var sourceLanguage: Language {
        Language.named(sourceLangCode) ?? Language(code: sourceLangCode, name: sourceLangCode, nativeName: "", flag: "")
    }

    public var targetLanguage: Language {
        Language.named(targetLangCode) ?? Language(code: targetLangCode, name: targetLangCode, nativeName: "", flag: "")
    }

    /// The row as the server stores it. `identity` is what a delete on either
    /// side names, so the two never disagree.
    public var wireEntry: HistoryEntry {
        HistoryEntry(
            id: identity.uuidString,
            sourceText: sourceText,
            translatedText: translatedText,
            sourceLang: sourceLangCode,
            targetLang: targetLangCode,
            userContext: userContext,
            createdAt: ISODate.fractional.format(createdAt)
        )
    }

    /// What the search field matches against.
    public func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return true }
        return sourceText.lowercased().contains(needle)
            || translatedText.lowercased().contains(needle)
            || userContext.lowercased().contains(needle)
            || sourceLanguage.name.lowercased().contains(needle)
            || targetLanguage.name.lowercased().contains(needle)
    }
}

/// A saved situation. Presets from `/api/config` are not copied in here — this
/// holds only what the user wrote, so a server-side rename is not overwritten
/// by a stale local copy.
@Model
public final class ContextTemplate {
    public var title: String = ""
    public var situation: String = ""
    public var isPinned: Bool = false
    public var createdAt: Date = Date()
    /// Remote presets get a server id; user templates keep theirs empty.
    public var remoteID: String?

    public init(title: String, situation: String, isPinned: Bool = false, createdAt: Date = Date(), remoteID: String? = nil) {
        self.title = title
        self.situation = situation
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.remoteID = remoteID
    }
}

/// The container used by the app and by the tests.
public enum SlowglotStore {
    public static let schema = Schema([TranslationRecord.self, ContextTemplate.self])

    /// Opens the store, and never crashes the caller.
    ///
    /// If the on-disk store cannot be opened — an attribute added without a
    /// migration, a corrupt file — the old store is moved aside and a fresh one
    /// is created, so the app keeps working and history starts empty instead of
    /// taking the screen down. That is the correct trade: a local history is a
    /// convenience, the translator is the product.
    public static func container(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)

        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            guard !inMemory else { throw error }
            // Keep the unreadable store for a postmortem instead of deleting it.
            quarantineStore()
            return try ModelContainer(for: schema, configurations: [configuration])
        }
    }

    /// Moves the store and its sidecars to a timestamped folder beside them.
    private static func quarantineStore() {
        let fileManager = FileManager.default
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return }
        let folder = support.appendingPathComponent("Slowglot", isDirectory: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let bin = folder.appendingPathComponent("unreadable-\(stamp)", isDirectory: true)

        let names = ["default.store", "default.store-shm", "default.store-wal"]
        let existing = names
            .map { folder.appendingPathComponent($0) }
            .filter { fileManager.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return }

        try? fileManager.createDirectory(at: bin, withIntermediateDirectories: true)
        for file in existing {
            try? fileManager.moveItem(
                at: file,
                to: bin.appendingPathComponent(file.lastPathComponent)
            )
        }
    }
}
