import Foundation
import SwiftData
import SlowglotKit

/// Keeps the device and the account in step.
///
/// The device is the fast path: a translation is written locally the moment it
/// arrives, so history works offline and the list updates without a request.
/// The server is the durable copy, so history follows the account to a new
/// phone. Every operation is best effort — a failed sync leaves the local row
/// unsynced and the next launch retries it.
@MainActor
enum HistorySync {
    /// Pulls the account's history into the local store, then pushes anything
    /// that only exists here. Called when history first appears and on pull to
    /// refresh.
    static func pull(into context: ModelContext, api: APIClient) async {
        guard let remote = try? await api.history() else { return }

        let local = (try? context.fetch(FetchDescriptor<TranslationRecord>())) ?? []
        var byID = Dictionary(uniqueKeysWithValues: local.map { ($0.id.uuidString, $0) })

        // Server rows the device has not seen yet.
        for entry in remote where byID[entry.id] == nil {
            let record = TranslationRecord.from(entry)
            context.insert(record)
            byID[entry.id] = record
        }

        // Rows the server no longer has: they were deleted on another device.
        let remoteIDs = Set(remote.map(\.id))
        for record in local where !remoteIDs.contains(record.id.uuidString) && record.isSynced {
            context.delete(record)
        }

        // Rows that only exist here.
        for record in local where !record.isSynced {
            let entry = record.wireEntry
            if let _ = try? await api.saveHistory(entry) {
                record.isSynced = true
            }
        }

        try? context.save()
    }

    /// Saves one row locally and, when it was not already accepted, on the
    /// server. `isSynced` is the only state that matters: false means retry.
    static func save(_ record: TranslationRecord, context: ModelContext, api: APIClient) {
        try? context.save()
        guard !record.isSynced else { return }
        let entry = record.wireEntry
        Task {
            if let _ = try? await api.saveHistory(entry) {
                record.isSynced = true
                try? context.save()
            }
        }
    }

    /// Deletes locally at once and on the server in the background. The UI never
    /// waits for the network.
    static func delete(_ records: [TranslationRecord], context: ModelContext, api: APIClient) {
        let ids = records.map { $0.id.uuidString }
        for record in records {
            context.delete(record)
        }
        try? context.save()
        guard !ids.isEmpty else { return }
        Task {
            if ids.count == 1 {
                try? await api.deleteHistory(id: ids[0])
            } else {
                try? await api.deleteHistory(ids: ids)
            }
        }
    }

    static func clear(context: ModelContext, api: APIClient) {
        let all = (try? context.fetch(FetchDescriptor<TranslationRecord>())) ?? []
        for record in all {
            context.delete(record)
        }
        try? context.save()
        Task { try? await api.clearHistory() }
    }

    /// Retries rows that failed to sync earlier. Cheap when there are none: one
    /// fetch, no request.
    static func retryPending(context: ModelContext, api: APIClient) async {
        let pending = (try? context.fetch(
            FetchDescriptor<TranslationRecord>(predicate: #Predicate { $0.isSynced == false })
        )) ?? []
        guard !pending.isEmpty else { return }
        for record in pending {
            let entry = record.wireEntry
            if let _ = try? await api.saveHistory(entry) {
                record.isSynced = true
            }
        }
        try? context.save()
    }
}
