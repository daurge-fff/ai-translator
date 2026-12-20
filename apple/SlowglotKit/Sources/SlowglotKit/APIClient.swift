import Foundation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Thin async wrapper over the Contextual Translator API.
///
/// One actor, one `URLSession`. Every request carries `x-device-id`, and
/// `Authorization: Bearer <Google ID token>` when a token is present. Errors map
/// to ``APIError`` so a view never has to know about status codes.
public actor APIClient {
    public static let productionBaseURL = URL(string: "https://translator.clearn.top")!

    private let baseURL: URL
    private let session: URLSession
    private var idToken: String?
    private var deviceID: String

    /// Called once when a request answers 401. The app uses it to renew the
    /// Google token and replay, so a stale hour-old token is invisible.
    private var onUnauthorized: (@Sendable () async -> String?)?

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .useDefaultKeys
        return decoder
    }()

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .useDefaultKeys
        return encoder
    }()

    public init(
        baseURL: URL = APIClient.productionBaseURL,
        deviceID: String = Keychain.shared.deviceID(),
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.deviceID = deviceID
        self.session = session
    }

    // MARK: Session

    public func setIDToken(_ token: String?) {
        idToken = token
    }

    public var hasToken: Bool { idToken != nil }

    public func setUnauthorizedHandler(_ handler: (@Sendable () async -> String?)?) {
        onUnauthorized = handler
    }

    // MARK: Transport

    private func request<Response: Decodable>(
        _ method: String,
        _ path: String,
        body: (any Encodable)? = nil,
        query: [URLQueryItem] = [],
        retryingAfterRefresh: Bool = true
    ) async throws -> Response {
        let data = try await send(method, path, body: body, query: query, retryingAfterRefresh: retryingAfterRefresh)
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.decoding(error.localizedDescription)
        }
    }

    @discardableResult
    private func send(
        _ method: String,
        _ path: String,
        body: (any Encodable)? = nil,
        query: [URLQueryItem] = [],
        retryingAfterRefresh: Bool = true
    ) async throws -> Data {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }

        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue(deviceID, forHTTPHeaderField: "x-device-id")
        // Only for triage in the admin list: the device and the build a request
        // came from. Never used for a decision.
        for (name, value) in await Self.clientHeaders() {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let idToken { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        if let body {
            do {
                request.httpBody = try encoder.encode(AnyEncodable(body))
            } catch {
                throw APIError.decoding("Could not encode the request: \(error.localizedDescription)")
            }
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.transport((error as? URLError)?.localizedDescription ?? error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.transport("The response was not HTTP.")
        }

        switch http.statusCode {
        case 200..<300:
            return data

        case 401:
            // A token that expired while the app was open is the common case:
            // renew once and replay before telling the user to sign in.
            if retryingAfterRefresh, let refresh = onUnauthorized, let fresh = await refresh() {
                idToken = fresh
                return try await send(method, path, body: body, query: query, retryingAfterRefresh: false)
            }
            throw APIError.unauthorized(decodeError(data)?.error)

        case 403:
            let body = decodeError(data)
            if body?.reason != nil || body?.warningMessage != nil {
                throw APIError.banned(BanStatus(
                    banned: true,
                    reason: body?.reason,
                    warningMessage: body?.warningMessage,
                    expiresAt: body?.expiresAt
                ))
            }
            throw APIError.server(status: 403, message: body?.error ?? "Access denied.")

        default:
            throw APIError.server(status: http.statusCode, message: decodeError(data)?.error ?? "")
        }
    }

    private func decodeError(_ data: Data) -> ErrorBody? {
        try? decoder.decode(ErrorBody.self, from: data)
    }

    // MARK: Endpoints

    public func config() async throws -> AppConfig {
        try await request("GET", "/api/config")
    }

    public func translate(_ payload: TranslateRequest) async throws -> TranslationResult {
        try await request("POST", "/api/translate", body: payload)
    }

    public func banStatus() async throws -> BanStatus {
        try await request("GET", "/api/ban/status")
    }

    /// Name and picture for the signed-in account. The picture has to come from
    /// the server: a restored session has no Google token to read it from.
    public func me() async throws -> AccountProfile {
        try await request("GET", "/api/auth/me")
    }

    public func notifications() async throws -> [AppNotification] {
        let envelope: NotificationsEnvelope = try await request("GET", "/api/notifications")
        return envelope.notifications.sorted { $0.createdAt > $1.createdAt }
    }

    public func markNotificationRead(_ id: String) async throws {
        _ = try await send("POST", "/api/notifications/\(id)/read")
    }

    /// Every notification the backend has sent, for the admin log. The user's
    /// own list is `notifications()`; this one needs an administrator.
    public func allNotifications() async throws -> [AppNotification] {
        let envelope: NotificationsEnvelope = try await request("GET", "/api/notifications/all")
        return envelope.notifications.sorted { $0.createdAt > $1.createdAt }
    }

    public func deleteNotification(_ id: String) async throws {
        _ = try await send("DELETE", "/api/notifications/\(id)")
    }

    /// Deletes the visible subset of `ids` in one request, for the inbox's
    /// multi-select. Falls back to `deleteNotification` in `AppModel` when the
    /// deployed server predates the bulk route.
    public func deleteNotifications(ids: [String]) async throws {
        _ = try await send("POST", "/api/notifications/delete", body: NotificationBulkDelete(ids: ids))
    }

    public func clearNotifications() async throws {
        _ = try await send("DELETE", "/api/notifications")
    }

    // MARK: History

    public func history() async throws -> [HistoryEntry] {
        let envelope: HistoryEnvelope = try await request("GET", "/api/history")
        return envelope.entries
    }

    public func saveHistory(_ entry: HistoryEntry) async throws {
        _ = try await send("POST", "/api/history", body: entry)
    }

    public func deleteHistory(id: String) async throws {
        _ = try await send("DELETE", "/api/history/\(id)")
    }

    public func deleteHistory(ids: [String]) async throws {
        _ = try await send("DELETE", "/api/history", body: HistoryBulkDelete(ids: ids))
    }

    public func clearHistory() async throws {
        _ = try await send("DELETE", "/api/history", body: HistoryBulkDelete(all: true))
    }

    // MARK: Admin

    /// Exchanges a verified Apple identity token for a server session. The
    /// session token is what the app stores and sends as the bearer from then
    /// on; Apple identity tokens are short-lived and have no refresh flow.
    public func appleSession(identityToken: String, name: String?) async throws -> AppleSession {
        try await request(
            "POST",
            "/api/auth/apple",
            body: AppleAuthRequest(identityToken: identityToken, name: name)
        )
    }

    public func sendNotification(_ request: NotificationRequest) async throws {
        _ = try await send("POST", "/api/notifications/send", body: request)
    }

    public func dismissIncident(id: String) async throws {
        _ = try await send("POST", "/api/admin/incidents/\(id)/dismiss")
    }

    public func deleteIncident(id: String) async throws {
        _ = try await send("DELETE", "/api/admin/incidents/\(id)")
    }

    public func deleteIncidents(ids: [String]) async throws {
        _ = try await send("POST", "/api/admin/incidents/delete", body: IncidentBulkDelete(ids: ids))
    }

    public func clearIncidents() async throws {
        _ = try await send("DELETE", "/api/admin/incidents")
    }

    public func incidents() async throws -> [Incident] {
        let envelope: IncidentEnvelope = try await request("GET", "/api/admin/incidents")
        return envelope.incidents
    }

    public func accessControl() async throws -> [Ban] {
        let data = try await send("GET", "/api/admin/access-control")
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.decoding("access-control is not an object")
        }
        var bans: [Ban] = []
        for (key, kind) in [("bannedUsers", "user"), ("bannedDevices", "device"), ("bannedIPs", "ip")] {
            guard let map = object[key] as? [String: Any] else { continue }
            for (value, raw) in map {
                guard
                    let entry = raw as? [String: Any],
                    let encoded = try? JSONSerialization.data(withJSONObject: entry.merged(with: ["value": value, "type": kind])),
                    let ban = try? decoder.decode(Ban.self, from: encoded)
                else { continue }
                bans.append(ban)
            }
        }
        return bans.sorted { $0.bannedAt > $1.bannedAt }
    }

    // MARK: Admin accounts

    /// Usage by hour, day or month, optionally for one account.
    public func adminUsage(bucket: String, email: String? = nil, date: String? = nil) async throws -> UsageSeries {
        var items = [URLQueryItem(name: "bucket", value: bucket)]
        if let email, !email.trimmingCharacters(in: .whitespaces).isEmpty {
            items.append(URLQueryItem(name: "email", value: email))
        }
        if let date, !date.isEmpty {
            items.append(URLQueryItem(name: "date", value: date))
        }
        return try await request("GET", "/api/admin/usage", query: items)
    }

    public func adminUsers(query: String? = nil) async throws -> [AdminUser] {
        var items: [URLQueryItem] = []
        if let query, !query.trimmingCharacters(in: .whitespaces).isEmpty {
            items.append(URLQueryItem(name: "query", value: query))
        }
        let envelope: AdminUsersEnvelope = try await request("GET", "/api/admin/users", query: items)
        return envelope.users
    }

    public func adminStats() async throws -> AdminStats {
        try await request("GET", "/api/admin/stats")
    }

    public func addBan(_ ban: BanRequest) async throws {
        _ = try await send("POST", "/api/admin/bans", body: ban)
    }

    public func removeBan(value: String, type: String) async throws {
        let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
        _ = try await send("DELETE", "/api/admin/bans/\(type)/\(encoded)")
    }

    // MARK: Health

    /// The client identity sent with every request.
    nonisolated private static func clientHeaders() async -> [(String, String)] {
        #if os(iOS)
        let (model, os) = await MainActor.run {
            (UIDevice.current.model, UIDevice.current.systemVersion)
        }
        #elseif os(macOS)
        let model = "Mac"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #else
        let model = "unknown"
        let os = "unknown"
        #endif
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return [
            ("x-device-model", model),
            ("x-os-version", os),
            ("x-app-version", build.isEmpty ? version : "\(version)(\(build))"),
        ]
    }

    /// Nil when the host is unreachable; otherwise the reported status string.
    ///
    /// `/health` is the path the service has always served; `/api/health` is the
    /// versioned alias added later. Both are tried, because a server that has
    /// only one of them is reachable either way — a 404 on a probe path is not
    /// an outage.
    public func health() async -> String? {
        struct Health: Decodable { let status: String }
        for path in ["/health", "/api/health"] {
            if let answer: Health = try? await request("GET", path, retryingAfterRefresh: false) {
                return answer.status
            }
        }
        return nil
    }
}

// MARK: - Helpers

/// Erases the concrete type so `send` can accept any `Encodable`.
private struct AnyEncodable: Encodable {
    private let encodeIt: (Encoder) throws -> Void

    init(_ wrapped: any Encodable) {
        encodeIt = { try wrapped.encode(to: $0) }
    }

    func encode(to encoder: Encoder) throws {
        try encodeIt(encoder)
    }
}

private extension Dictionary where Key == String, Value == Any {
    func merged(with other: [String: Any]) -> [String: Any] {
        merging(other) { _, new in new }
    }
}
