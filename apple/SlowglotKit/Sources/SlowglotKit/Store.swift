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
    public var id: UUID = UUID()
    /// `Auto`, `ru`, `en-US`, …
    public var sourceLangCode: String = ""
    public var targetLangCode: String = ""
    /// The situation the user described, kept so "translate again" is faithful.
    public var userContext: String = ""
    public var createdAt: Date = Date()
    /// Groups translations requested in one debounced burst, so the history
    /// shows one entry per finished thought instead of one per keystroke.
    public var groupID: UUID = UUID()
    /// Whether the server has this row. A translation made offline is saved
    /// locally first and synced later.
    public var isSynced: Bool = false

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

    /// The row as the server stores it. `id` is the persistent identity, so a
    /// delete on the server and a delete on the device name the same row.
    public var wireEntry: HistoryEntry {
        HistoryEntry(
            id: id.uuidString,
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

    /// `inMemory: true` gives tests a throwaway store.
    public static func container(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
