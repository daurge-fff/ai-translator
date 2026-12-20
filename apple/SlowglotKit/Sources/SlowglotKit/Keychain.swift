import Foundation
#if canImport(Security)
import Security
#endif

/// Keychain storage for the Google ID token and the account identity.
///
/// `kSecClassGenericPassword` with `kSecAttrAccessibleAfterFirstUnlock` — the
/// token must survive a reboot before the first unlock (the system may relaunch
/// the app in the background) but does not belong in the backup-eligible tier.
///
/// One service, one account name per key: a token written by the iOS build and
/// by the macOS build stay separate because the service string carries the
/// bundle identifier.
public struct Keychain: Sendable {
    public static let shared = Keychain(service: "top.clearn.slowglot")

    private let service: String

    public init(service: String) {
        self.service = service
    }

    public enum Key: String, Sendable, CaseIterable {
        case idToken = "google.id.token"
        case email = "google.email"
        case displayName = "google.display.name"
        case avatarURL = "google.avatar.url"
        case provider = "auth.provider"
        case deviceID = "device.id"
    }

    // MARK: Read / write

    public func string(for key: Key) -> String? {
        #if canImport(Security)
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
        #else
        return nil
        #endif
    }

    public func set(_ value: String, for key: Key) {
        guard let data = value.data(using: .utf8) else { return }
        #if canImport(Security)
        var query = baseQuery(for: key)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            query.merge(attributes) { _, new in new }
            SecItemAdd(query as CFDictionary, nil)
        }
        #endif
    }

    public func remove(_ key: Key) {
        #if canImport(Security)
        SecItemDelete(baseQuery(for: key) as CFDictionary)
        #endif
    }

    /// Removes the sign-in only. The device identifier is deliberately kept:
    /// it is what a ban and a notification target, and a new one on every sign
    /// out would make the app look like a different device to the server.
    public func clearSession() {
        remove(.idToken)
        remove(.email)
        remove(.displayName)
        remove(.avatarURL)
        remove(.provider)
    }

    /// Every key this service owns. Only tests use it.
    public func removeAll() {
        for key in Key.allCases { remove(key) }
    }

    // MARK: Device identity

    /// Stable per-install identifier sent as `x-device-id`. Created on first use
    /// and kept in the keychain so a reinstall-free update keeps the same id,
    /// which is what bans and notifications are keyed on.
    public func deviceID() -> String {
        if let existing = string(for: .deviceID), !existing.isEmpty { return existing }
        let fresh = UUID().uuidString
        set(fresh, for: .deviceID)
        return fresh
    }

    // MARK: Private

    private func baseQuery(for key: Key) -> [String: Any] {
        #if canImport(Security)
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
        #else
        return [:]
        #endif
    }
}
