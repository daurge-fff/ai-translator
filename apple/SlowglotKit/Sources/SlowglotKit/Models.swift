import Foundation

// MARK: - Config

/// `GET /api/config` — the presets the server ships with.
public struct AppConfig: Codable, Hashable, Sendable {
    public struct Preset: Codable, Hashable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let context: String

        public init(id: String, title: String, context: String) {
            self.id = id
            self.title = title
            self.context = context
        }
    }

    public let version: String?
    public let defaultTemperature: Double?
    public let maxTokens: Int?
    public let presetContexts: [Preset]
    public let reduceTransparencySupported: Bool?

    public init(
        version: String? = nil,
        defaultTemperature: Double? = nil,
        maxTokens: Int? = nil,
        presetContexts: [Preset] = [],
        reduceTransparencySupported: Bool? = nil
    ) {
        self.version = version
        self.defaultTemperature = defaultTemperature
        self.maxTokens = maxTokens
        self.presetContexts = presetContexts
        self.reduceTransparencySupported = reduceTransparencySupported
    }
}

// MARK: - Translate

public struct TranslateRequest: Codable, Hashable, Sendable {
    public var sourceText: String
    public var sourceLang: String
    public var targetLang: String
    public var userContext: String
    public var regionalVariant: String

    public init(
        sourceText: String,
        sourceLang: String,
        targetLang: String,
        userContext: String = "",
        regionalVariant: String = ""
    ) {
        self.sourceText = sourceText
        self.sourceLang = sourceLang
        self.targetLang = targetLang
        self.userContext = userContext
        self.regionalVariant = regionalVariant
    }
}

/// `POST /api/translate` result. The server echoes the request back, which lets
/// a saved history row be reopened without asking again.
public struct TranslationResult: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(timestamp)-\(sourceText.hashValue)" }

    public let translation: String
    public let sourceText: String
    public let sourceLang: String
    public let targetLang: String
    public let contextUsed: String
    public let timestamp: String

    public init(
        translation: String,
        sourceText: String,
        sourceLang: String,
        targetLang: String,
        contextUsed: String = "",
        timestamp: String = ""
    ) {
        self.translation = translation
        self.sourceText = sourceText
        self.sourceLang = sourceLang
        self.targetLang = targetLang
        self.contextUsed = contextUsed
        self.timestamp = timestamp
    }
}

// MARK: - History

/// One row as the server stores it. The client sends the whole row rather than
/// an id alone so a translation made offline can be synced later.
public struct HistoryEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public var sourceText: String
    public var translatedText: String
    public var sourceLang: String
    public var targetLang: String
    public var userContext: String
    public var createdAt: String

    public init(
        id: String,
        sourceText: String,
        translatedText: String,
        sourceLang: String,
        targetLang: String,
        userContext: String = "",
        createdAt: String
    ) {
        self.id = id
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.sourceLang = sourceLang
        self.targetLang = targetLang
        self.userContext = userContext
        self.createdAt = createdAt
    }
}

public struct HistoryEnvelope: Codable, Sendable {
    public let entries: [HistoryEntry]
}

/// `DELETE /api/history` — either a list of ids or the whole account.
public struct HistoryBulkDelete: Codable, Sendable {
    public let ids: [String]
    public let all: Bool

    public init(ids: [String] = [], all: Bool = false) {
        self.ids = ids
        self.all = all
    }
}

// MARK: - Ban

/// `GET /api/ban/status`. A ban blocks translation (403) but not the rest of
/// the app, so the UI treats it as a banner rather than a wall.
public struct BanStatus: Codable, Hashable, Sendable {
    public let banned: Bool
    public let reason: String?
    public let warningMessage: String?
    public let expiresAt: String?

    public init(banned: Bool = false, reason: String? = nil, warningMessage: String? = nil, expiresAt: String? = nil) {
        self.banned = banned
        self.reason = reason
        self.warningMessage = warningMessage
        self.expiresAt = expiresAt
    }

    public static let clear = BanStatus()

    public var expiresAtDate: Date? {
        guard let expiresAt, !expiresAt.isEmpty else { return nil }
        return ISODate.parse(expiresAt)
    }

    /// `true` when the ban has no end date.
    public var isPermanent: Bool { expiresAt?.isEmpty ?? true }
}

// MARK: - Notifications

public struct AppNotification: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let body: String
    public let createdAt: String
    /// The user's inbox alone carries the reader's own state, and only there is
    /// it meaningful: the same row is read for one account and not for another.
    public let isRead: Bool
    /// The admin log's extra columns: who sent the message and who it went to.
    /// Both endpoints decode into this type, so they stay optional.
    public let sentBy: String?
    public let targetEmail: String?
    public let targetDeviceId: String?

    public init(
        id: String,
        title: String,
        body: String,
        createdAt: String = "",
        isRead: Bool = false,
        sentBy: String? = nil,
        targetEmail: String? = nil,
        targetDeviceId: String? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.isRead = isRead
        self.sentBy = sentBy
        self.targetEmail = targetEmail
        self.targetDeviceId = targetDeviceId
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, body, createdAt, isRead
        case sentBy, targetEmail, targetDeviceId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        isRead = try c.decodeIfPresent(Bool.self, forKey: .isRead) ?? false

        // Old records store an empty string where the newer ones store null.
        // Normalising here lets "no target" mean everyone in one place.
        let sender = try c.decodeIfPresent(String.self, forKey: .sentBy)
        let email = try c.decodeIfPresent(String.self, forKey: .targetEmail)
        let device = try c.decodeIfPresent(String.self, forKey: .targetDeviceId)
        sentBy = sender?.isEmpty == false ? sender : nil
        targetEmail = email?.isEmpty == false ? email : nil
        targetDeviceId = device?.isEmpty == false ? device : nil
    }

    public var createdDate: Date? {
        ISODate.parse(createdAt)
    }
}

public struct NotificationsEnvelope: Codable, Sendable {
    public let notifications: [AppNotification]
}

// MARK: - Admin data

public struct AdminUser: Codable, Hashable, Sendable, Identifiable {
    public let email: String
    public let deviceId: String
    public let name: String
    /// Provider picture, empty for accounts whose provider never sent one.
    public let avatar: String?
    public let lastSeen: String
    public let translations: Int
    public let incidents: Int
    public let isBanned: Bool
    public let isAdmin: Bool
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let costUsd: Double?

    public var id: String { email.isEmpty ? deviceId : email }

    public init(
        email: String,
        deviceId: String,
        name: String,
        avatar: String? = nil,
        lastSeen: String,
        translations: Int,
        incidents: Int,
        isBanned: Bool,
        isAdmin: Bool,
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        costUsd: Double? = nil
    ) {
        self.email = email
        self.deviceId = deviceId
        self.name = name
        self.avatar = avatar
        self.lastSeen = lastSeen
        self.translations = translations
        self.incidents = incidents
        self.isBanned = isBanned
        self.isAdmin = isAdmin
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.costUsd = costUsd
    }

    public var lastSeenDate: Date? { ISODate.parse(lastSeen) }
    public var display: String { email.isEmpty ? deviceId : email }
    public var initials: String {
        let source = email.isEmpty ? name : email
        let letters = source.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

public struct AdminStats: Codable, Hashable, Sendable {
    public struct Day: Codable, Hashable, Sendable, Identifiable {
        public let date: String
        public let translations: Int
        public let incidents: Int
        public let inputTokens: Int?
        public let outputTokens: Int?
        public let costUsd: Double?
        public var id: String { date }

        public init(
            date: String,
            translations: Int = 0,
            incidents: Int = 0,
            inputTokens: Int? = nil,
            outputTokens: Int? = nil,
            costUsd: Double? = nil
        ) {
            self.date = date
            self.translations = translations
            self.incidents = incidents
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
            self.costUsd = costUsd
        }
    }

    public let users: Int
    public let translations: Int
    public let incidents: Int
    public let activeBans: Int
    public let notifications: Int
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let totalTokens: Int?
    public let costUsd: Double?
    public let generatedAt: String
    public let series: [Day]

    public init(
        users: Int = 0,
        translations: Int = 0,
        incidents: Int = 0,
        activeBans: Int = 0,
        notifications: Int = 0,
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        totalTokens: Int? = nil,
        costUsd: Double? = nil,
        generatedAt: String = "",
        series: [Day] = []
    ) {
        self.users = users
        self.translations = translations
        self.incidents = incidents
        self.activeBans = activeBans
        self.notifications = notifications
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.costUsd = costUsd
        self.generatedAt = generatedAt
        self.series = series
    }
}

public struct AdminUsersEnvelope: Codable, Sendable {
    public let users: [AdminUser]
    public let count: Int?
}

/// One column of the usage chart: a stretch of time and what it cost.
public struct UsageBucket: Codable, Sendable, Hashable, Identifiable {
    public let label: String
    public let inputTokens: Int
    public let outputTokens: Int
    public let totalTokens: Int
    public let costUsd: Double
    public let translations: Int

    public var id: String { label }

    public init(
        label: String,
        inputTokens: Int,
        outputTokens: Int,
        totalTokens: Int,
        costUsd: Double,
        translations: Int
    ) {
        self.label = label
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.costUsd = costUsd
        self.translations = translations
    }
}

/// A zero-filled window of usage plus its totals.
public struct UsageSeries: Codable, Sendable {
    public let bucket: String
    public let series: [UsageBucket]
    public let inputTokens: Int
    public let outputTokens: Int
    public let totalTokens: Int
    public let costUsd: Double
    public let translations: Int

    public init(
        bucket: String,
        series: [UsageBucket],
        inputTokens: Int,
        outputTokens: Int,
        totalTokens: Int,
        costUsd: Double,
        translations: Int
    ) {
        self.bucket = bucket
        self.series = series
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.costUsd = costUsd
        self.translations = translations
    }
}

/// The account behind the current token. The avatar is stored by the server
/// because it only arrives inside a Google ID token, which a restored session
/// no longer has.
public struct AccountProfile: Codable, Sendable {
    public let email: String
    public let name: String
    public let avatar: String
    public let isAdmin: Bool
}

// MARK: - Apple session

public struct AppleSession: Codable, Sendable {
    public let token: String
    public let email: String
    public let name: String
    public let expiresAt: String
}

public struct AppleAuthRequest: Codable, Sendable {
    public let identityToken: String
    public let name: String?

    public init(identityToken: String, name: String?) {
        self.identityToken = identityToken
        self.name = name
    }
}

public struct NotificationBulkDelete: Codable, Sendable {
    public let ids: [String]

    public init(ids: [String]) {
        self.ids = ids
    }
}

/// `POST /api/notifications/send` — an admin message to one account or device.
/// The recipient sees it in the app on next launch, which is how a warning or a
/// ban explanation reaches someone without email.
public struct NotificationRequest: Codable, Sendable {
    public let title: String
    public let body: String
    public let targetEmail: String?
    public let targetDeviceId: String?

    public init(title: String, body: String, targetEmail: String? = nil, targetDeviceId: String? = nil) {
        self.title = title
        self.body = body
        self.targetEmail = targetEmail
        self.targetDeviceId = targetDeviceId
    }
}

// MARK: - Admin

public struct Incident: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let timestamp: String
    public let user: String
    public let deviceId: String
    public let ip: String
    public let snippet: String
    /// Why it was blocked: the family and the pattern that matched.
    public let pattern: String
    public let severity: String
    /// What the client reported, so an operator can tell a phone from a script.
    public let deviceModel: String?
    public let osVersion: String?
    public let appVersion: String?
    /// 0–100 from the detector. It explains the severity.
    public let score: Int?
    public let family: String?
    public let dismissed: Bool

    public init(
        id: String, timestamp: String, user: String, deviceId: String,
        ip: String, snippet: String, pattern: String, severity: String,
        deviceModel: String? = nil, osVersion: String? = nil, appVersion: String? = nil,
        score: Int? = nil, family: String? = nil, dismissed: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.user = user
        self.deviceId = deviceId
        self.ip = ip
        self.snippet = snippet
        self.pattern = pattern
        self.severity = severity
        self.deviceModel = deviceModel
        self.osVersion = osVersion
        self.appVersion = appVersion
        self.score = score
        self.family = family
        self.dismissed = dismissed
    }

    private enum CodingKeys: String, CodingKey {
        case id, timestamp, user, deviceId, ip, snippet, pattern, severity
        case deviceModel, osVersion, appVersion, score, family, dismissed
    }

    /// Old records predate the context fields, so every one of them is optional
    /// on the wire rather than failing the whole list.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        timestamp = try c.decodeIfPresent(String.self, forKey: .timestamp) ?? ""
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? ""
        deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId) ?? ""
        ip = try c.decodeIfPresent(String.self, forKey: .ip) ?? ""
        snippet = try c.decodeIfPresent(String.self, forKey: .snippet) ?? ""
        pattern = try c.decodeIfPresent(String.self, forKey: .pattern) ?? ""
        severity = try c.decodeIfPresent(String.self, forKey: .severity) ?? "low"
        deviceModel = try c.decodeIfPresent(String.self, forKey: .deviceModel)
        osVersion = try c.decodeIfPresent(String.self, forKey: .osVersion)
        appVersion = try c.decodeIfPresent(String.self, forKey: .appVersion)
        score = try c.decodeIfPresent(Int.self, forKey: .score)
        family = try c.decodeIfPresent(String.self, forKey: .family)
        dismissed = try c.decodeIfPresent(Bool.self, forKey: .dismissed) ?? false
    }
}

public struct IncidentEnvelope: Codable, Sendable {
    public let incidents: [Incident]
}

public struct IncidentBulkDelete: Codable, Sendable {
    public let ids: [String]

    public init(ids: [String]) {
        self.ids = ids
    }
}

public struct Ban: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(type)-\(value)" }

    public let value: String
    public let type: String
    public let reason: String
    public let warningMessage: String
    public let bannedAt: String
    public let bannedBy: String
    public let expiresAt: String?

    private enum CodingKeys: String, CodingKey {
        case value, type, reason, warningMessage, bannedAt, bannedBy, expiresAt
    }

    /// Every field but the value is optional on the wire: an old record may
    /// predate a field, and a ban that cannot be decoded hides a banned user.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = try c.decode(String.self, forKey: .value)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "user"
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        warningMessage = try c.decodeIfPresent(String.self, forKey: .warningMessage) ?? ""
        bannedAt = try c.decodeIfPresent(String.self, forKey: .bannedAt) ?? ""
        bannedBy = try c.decodeIfPresent(String.self, forKey: .bannedBy) ?? ""
        expiresAt = try c.decodeIfPresent(String.self, forKey: .expiresAt)
    }

    public init(
        value: String, type: String, reason: String = "", warningMessage: String = "",
        bannedAt: String = "", bannedBy: String = "", expiresAt: String? = nil
    ) {
        self.value = value
        self.type = type
        self.reason = reason
        self.warningMessage = warningMessage
        self.bannedAt = bannedAt
        self.bannedBy = bannedBy
        self.expiresAt = expiresAt
    }
}

public struct BanRequest: Codable, Sendable {
    public let value: String
    public let type: String
    public let reason: String
    public let warningMessage: String
    public let expiresAt: String?

    public init(value: String, type: String, reason: String, warningMessage: String = "", expiresAt: String? = nil) {
        self.value = value
        self.type = type
        self.reason = reason
        self.warningMessage = warningMessage
        self.expiresAt = expiresAt
    }
}

// MARK: - Shared parsing

public enum ISODate {
    /// The backend writes `2026-12-08T10:00:00.000Z`. `ISO8601FormatStyle` is a
    /// `Sendable` value type, so it is safe to share (unlike `ISO8601DateFormatter`).
    public static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    static let plain = Date.ISO8601FormatStyle()
    /// Admin series rows are calendar days, `2026-12-08`, not instants. Without
    /// this the axis labels of every chart parsed to nothing.
    static let dateOnly = Date.ISO8601FormatStyle().year().month().day()

    /// Accepts both the fractional (server) and the plain (older rows) form,
    /// and the day-only form used by the usage series.
    public static func parse(_ value: String) -> Date? {
        if let date = try? fractional.parse(value) { return date }
        if let date = try? plain.parse(value) { return date }
        return try? dateOnly.parse(value)
    }
}
