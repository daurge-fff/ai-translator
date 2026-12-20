import Foundation
import Observation
#if canImport(GoogleSignIn)
@preconcurrency import GoogleSignIn
#endif

/// Who is signed in, as the UI needs it. The ID token is deliberately *not* part
/// of the observable state: it changes every hour and nothing on screen should
/// redraw because of that.
public struct UserProfile: Hashable, Sendable {
    public var email: String
    public var displayName: String
    public var avatarURL: URL?

    public init(email: String, displayName: String, avatarURL: URL? = nil) {
        self.email = email
        self.displayName = displayName
        self.avatarURL = avatarURL
    }

    public var initials: String {
        let words = displayName.split(separator: " ").prefix(2)
        let letters = words.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    public var isAdmin: Bool { Self.adminEmails.contains(email.lowercased()) }

    /// Mirrors the server's ADMIN_EMAILS. Shown as a badge, never used as a
    /// permission check — the server decides that.
    public static let adminEmails: Set<String> = ["germangpt3@gmail.com"]
}

public enum AuthState: Sendable, Equatable {
    /// Before the keychain has been read.
    case restoring
    case signedOut
    case signedIn(UserProfile)
}

/// Owns the Google session: restore on launch, interactive sign-in, silent token
/// renewal, sign-out.
///
/// The ID token lives in the keychain and in memory only. The Google SDK keeps
/// its own refresh token in the keychain too, so a launch after an hour away can
/// renew without a browser.
@MainActor
@Observable
public final class AuthSession {
    public private(set) var state: AuthState = .restoring
    public private(set) var isSigningIn = false
    /// Set when interactive sign-in failed; cleared on the next attempt.
    public private(set) var lastError: String?
    /// True when the token could not be renewed and the only way forward is the
    /// Google sheet. The profile stays visible; every request would answer 401
    /// until the banner is acted on, so the UI must not pretend all is well.
    public private(set) var needsSignIn = false

    private let keychain: Keychain
    private var idToken: String?
    private let api = APIClient()

    public init(keychain: Keychain = .shared) {
        self.keychain = keychain
    }

    // MARK: Configuration

    /// Public identifiers, not secrets. They live in one place so a different
    /// Google Cloud project only needs these two lines changed.
    public enum Google {
        /// iOS / macOS OAuth client — owns the redirect scheme in Info.plist.
        public static let iOSClientID = "841057078666-7ro3biov52o9sspkr5p7v1mkaejsbu2l.apps.googleusercontent.com"
        /// Web client — the backend validates `aud` against this value.
        public static let serverClientID = "841057078666-fmstis3g9qm2tlp7bisf0reh69q2173l.apps.googleusercontent.com"
        /// The URL scheme Google redirects back to.
        public static let redirectScheme = "com.googleusercontent.apps.841057078666-7ro3biov52o9sspkr5p7v1mkaejsbu2l"

        public static var isConfigured: Bool {
            !iOSClientID.isEmpty && !serverClientID.isEmpty
        }
    }

    public static var isAvailable: Bool {
        #if canImport(GoogleSignIn)
        return Google.isConfigured
        #else
        return false
        #endif
    }

    // MARK: Lifecycle

    /// Reads the keychain, then asks the SDK to restore and renew in the
    /// background. Called once from the app's first frame.
    public func restore() async {
        let storedEmail = keychain.string(for: .email)
        let storedName = keychain.string(for: .displayName)
        let storedAvatar = keychain.string(for: .avatarURL)
        let storedToken = keychain.string(for: .idToken)

        if let storedEmail, !storedEmail.isEmpty {
            state = .signedIn(UserProfile(
                email: storedEmail,
                displayName: storedName ?? storedEmail,
                avatarURL: storedAvatar.flatMap(URL.init(string:))
            ))
            idToken = storedToken.flatMap { $0.isEmpty ? nil : $0 }
        }

        // An Apple session is a server token. Apple gives a native app no
        // refresh token, so there is nothing to restore from an SDK: the stored
        // session is used until the server rejects it.
        if keychain.string(for: .provider) == "apple" {
            if idToken == nil { state = .signedOut }
            return
        }

        #if canImport(GoogleSignIn)
        guard Self.isAvailable else {
            if state == .restoring { state = .signedOut }
            return
        }
        configureSDK()

        // Renew silently. A failure here is not a failure of the session: the
        // stored profile is still valid until a request answers 401.
        if let renewed = await restoreFromSDK() {
            persist(renewed.profile)
            persistToken(renewed.token)
            idToken = renewed.token
            needsSignIn = false
            state = .signedIn(renewed.profile)
        }
        #endif

        if case .restoring = state { state = .signedOut }
    }

    /// The handler `APIClient` calls on 401. Returns a fresh token, or nil when
    /// the user has to sign in again.
    public func renewedToken() async -> String? {
        if keychain.string(for: .provider) == "apple" {
            needsSignIn = true
            return nil
        }
        #if canImport(GoogleSignIn)
        guard Self.isAvailable, GIDSignIn.sharedInstance.hasPreviousSignIn() else {
            needsSignIn = true
            return nil
        }
        guard let renewed = await restoreFromSDK(forceRefresh: true) else {
            // The stored profile is still shown, but nothing can refresh the
            // token: the only way forward is the Google sheet again.
            needsSignIn = true
            return nil
        }
        needsSignIn = false
        persist(renewed.profile)
        persistToken(renewed.token)
        idToken = renewed.token
        state = .signedIn(renewed.profile)
        return renewed.token
        #else
        needsSignIn = true
        return nil
        #endif
    }

    public var currentToken: String? { idToken }

    /// Pulls the name and the picture the server kept for this account.
    ///
    /// The Google picture arrives only inside an ID token, and a restored
    /// session has no token of its own, so without this a device that signed in
    /// months ago keeps showing initials forever. Failure is silent: the stored
    /// profile is still valid.
    public func refreshProfile() async {
        guard case .signedIn(var profile) = state else { return }
        guard let remote = try? await api.me() else { return }

        var changed = false
        if !remote.name.isEmpty, remote.name != profile.displayName {
            profile.displayName = remote.name
            changed = true
        }
        if !remote.avatar.isEmpty,
           let url = URL(string: remote.avatar),
           url != profile.avatarURL {
            profile.avatarURL = url
            changed = true
        }
        guard changed else { return }
        persist(profile)
        state = .signedIn(profile)
    }

    // MARK: Sign in / out

    /// Runs the Google flow. Returns nil on success or a message for the UI.
    public func signIn() async -> String? {
        #if canImport(GoogleSignIn)
        guard Self.isAvailable else {
            return "Google sign-in is not configured in this build."
        }
        configureSDK()
        isSigningIn = true
        lastError = nil
        defer { isSigningIn = false }

        do {
            let signedIn = try await presentGoogleSignIn()
            guard !signedIn.token.isEmpty else {
                let message = "Google did not return an identity token."
                lastError = message
                return message
            }
            persist(signedIn.profile)
            persistToken(signedIn.token)
            keychain.set("google", for: .provider)
            idToken = signedIn.token
            needsSignIn = false
            state = .signedIn(signedIn.profile)
            return nil
        } catch {
            // A cancelled sheet is not an error worth showing.
            if (error as NSError).code == GIDSignInError.Code.canceled.rawValue { return nil }
            let message = Self.message(for: error)
            lastError = message
            return message
        }
        #else
        return "Google sign-in is not part of this build."
        #endif
    }

    /// Exchanges an Apple identity token for a server session and stores it.
    /// The server owns the long-lived token; Apple only signs the credential
    /// that starts the exchange.
    public func signInWithApple(identityToken: String, name: String, email: String?) async -> String? {
        isSigningIn = true
        lastError = nil
        defer { isSigningIn = false }

        do {
            let session = try await api.appleSession(
                identityToken: identityToken,
                name: name.isEmpty ? nil : name
            )
            let displayEmail = (email?.isEmpty == false ? email! : session.email)
            let displayName = name.isEmpty
                ? (session.name.isEmpty ? "Apple ID" : session.name)
                : name
            let profile = UserProfile(email: displayEmail, displayName: displayName)

            persist(profile)
            persistToken(session.token)
            keychain.set("apple", for: .provider)
            idToken = session.token
            needsSignIn = false
            state = .signedIn(profile)
            return nil
        } catch {
            let message = (error as? APIError)?.localizedDescription ?? error.localizedDescription
            lastError = message
            return message
        }
    }

    /// Ends the session. The device identifier survives: it identifies the
    /// installation, not the account, and a ban is keyed on it.
    public func signOut() {
        #if canImport(GoogleSignIn)
        if Self.isAvailable { GIDSignIn.sharedInstance.signOut() }
        #endif
        keychain.clearSession()
        idToken = nil
        lastError = nil
        needsSignIn = false
        state = .signedOut
    }

    public func clearError() { lastError = nil }

    /// Handles a redirect back from Google. Returns `true` when it belonged to
    /// the sign-in flow. The app target calls this from `onOpenURL` and never
    /// has to import the SDK itself.
    @discardableResult
    public static func handle(_ url: URL) -> Bool {
        #if canImport(GoogleSignIn)
        guard Google.isConfigured, url.scheme == Google.redirectScheme else { return false }
        return GIDSignIn.sharedInstance.handle(url)
        #else
        return false
        #endif
    }

    #if DEBUG
    /// Opens a session with a fixed profile and no token. Used for laying out
    /// screens and for UI tests, which cannot drive Google's browser flow. It is
    /// compiled out of release builds.
    /// Shows the sign-in screen without clearing the keychain, so the screen can
    /// be looked at without signing the real account out.
    public func forceSignedOut() {
        state = .signedOut
    }

    public func enterDemoSession(email: String = "germangpt3@gmail.com", name: String = "German Vitiaz") {
        let profile = UserProfile(email: email, displayName: name)
        state = .signedIn(profile)
    }
    #endif

    // MARK: Private

    private func persist(_ profile: UserProfile) {
        keychain.set(profile.email, for: .email)
        keychain.set(profile.displayName, for: .displayName)
        if let avatar = profile.avatarURL?.absoluteString {
            keychain.set(avatar, for: .avatarURL)
        } else {
            keychain.remove(.avatarURL)
        }
    }

    /// Empty strings are never written: a missing token means "sign in again",
    /// while an empty one would be sent as `Bearer ` and rejected as malformed.
    private func persistToken(_ token: String) {
        if token.isEmpty {
            keychain.remove(.idToken)
        } else {
            keychain.set(token, for: .idToken)
        }
        #if DEBUG
        // Claim *names* only, never values: enough to tell whether Google put a
        // picture in this token, without writing anything personal to a log.
        if let payload = token.split(separator: ".").dropFirst().first,
           let data = Data(base64Encoded: String(payload)
               .replacingOccurrences(of: "-", with: "+")
               .replacingOccurrences(of: "_", with: "/")
               .padding(toLength: ((payload.count + 3) / 4) * 4, withPad: "=", startingAt: 0)),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            print("[auth] id-token claims: \(object.keys.sorted().joined(separator: ","))")
        }
        #endif
    }

    #if canImport(GoogleSignIn)
    private func configureSDK() {
        // Only configure once; re-configuring resets in-flight state.
        if GIDSignIn.sharedInstance.configuration == nil {
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(
                clientID: Google.iOSClientID,
                serverClientID: Google.serverClientID
            )
        }
    }

    /// Everything the app needs from a Google user, already off the SDK object.
    /// The SDK's `GIDGoogleUser` is not `Sendable`, so it never leaves the actor.
    struct SignedIn: Sendable {
        let profile: UserProfile
        let token: String
    }

    /// Restores the stored Google user and makes sure the ID token is usable.
    ///
    /// `restorePreviousSignIn` answers from the SDK's own cache and refreshes in
    /// the background, so the token it returns is frequently the one that expired
    /// an hour ago. Handing that to the API is what produced "Missing or invalid
    /// Authorization header" on an app that looked signed in. The token is
    /// therefore exchanged for a fresh one here, before anyone uses it.
    private func restoreFromSDK(forceRefresh: Bool = false) async -> SignedIn? {
        await withCheckedContinuation { continuation in
            GIDSignIn.sharedInstance.restorePreviousSignIn { user, _ in
                guard let user else {
                    continuation.resume(returning: nil)
                    return
                }

                // A minute of slack: a token that expires while the request is in
                // flight is as useless as one that already has.
                let current = user.idToken
                let usable = !forceRefresh
                    && current?.tokenString.isEmpty == false
                    && (current?.expirationDate.map { $0.timeIntervalSinceNow > 60 } ?? false)

                if usable, let token = current?.tokenString {
                    continuation.resume(returning: Self.signedIn(user, token: token))
                    return
                }

                // Expired, expiring, or already rejected by the server: ask for a
                // new one before anyone sends it.
                user.refreshTokensIfNeeded { refreshed, _ in
                    // A failed refresh still leaves the profile, so a network blip
                    // does not sign the person out; they get the old token and a
                    // 401 later, which is recoverable.
                    let token = refreshed?.idToken?.tokenString
                    continuation.resume(returning: Self.signedIn(
                        user,
                        token: (token?.isEmpty == false) ? token : current?.tokenString
                    ))
                }
            }
        }
    }

    /// About to expire? Refresh, otherwise hand back the current token.
    private func refreshedToken(for user: GIDGoogleUser) async -> String? {
        guard let existing = user.idToken else { return nil }
        // `expirationDate` carries a minute of slack, so this is conservative.
        if existing.expirationDate.map({ $0 > Date() }) ?? false {
            return existing.tokenString
        }
        return await withCheckedContinuation { continuation in
            user.refreshTokensIfNeeded { refreshed, _ in
                continuation.resume(returning: refreshed?.idToken?.tokenString)
            }
        }
    }

    private func presentGoogleSignIn() async throws -> SignedIn {
        try await withCheckedThrowingContinuation { continuation in
            #if os(iOS)
            guard let presenter = Self.topViewController() else {
                continuation.resume(throwing: Self.noWindowError)
                return
            }
            // `profile` is requested explicitly: without it Google issues an ID
            // token with no `name` and no `picture`, which is why every account
            // showed initials and the server had nothing to store.
            GIDSignIn.sharedInstance.signIn(
                withPresenting: presenter,
                hint: nil,
                additionalScopes: ["profile"]
            ) { result, error in
                Self.finish(result, error, continuation)
            }
            #elseif os(macOS)
            guard let window = Self.keyWindow() else {
                continuation.resume(throwing: Self.noWindowError)
                return
            }
            GIDSignIn.sharedInstance.signIn(
                withPresenting: window,
                hint: nil,
                additionalScopes: ["profile"]
            ) { result, error in
                Self.finish(result, error, continuation)
            }
            #else
            continuation.resume(throwing: Self.unsupportedError)
            #endif
        }
    }

    nonisolated private static var noWindowError: NSError {
        NSError(domain: "Slowglot", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No window to present from."])
    }

    nonisolated private static var unsupportedError: NSError {
        NSError(domain: "Slowglot", code: -3,
                userInfo: [NSLocalizedDescriptionKey: "Google sign-in is not supported on this platform."])
    }

    nonisolated private static func signedIn(_ user: GIDGoogleUser?, token: String?) -> SignedIn? {
        guard let user, let token, !token.isEmpty else { return nil }
        return SignedIn(
            profile: UserProfile(
                email: user.profile?.email ?? "",
                displayName: user.profile?.name ?? user.profile?.email ?? "Account",
                avatarURL: user.profile?.imageURL(withDimension: 128)
            ),
            token: token
        )
    }

    nonisolated private static func finish(
        _ result: GIDSignInResult?,
        _ error: Error?,
        _ continuation: CheckedContinuation<SignedIn, any Error>
    ) {
        if let error {
            continuation.resume(throwing: error)
        } else if let result, let signedIn = signedIn(result.user, token: result.user.idToken?.tokenString) {
            continuation.resume(returning: signedIn)
        } else {
            continuation.resume(throwing: NSError(
                domain: "Slowglot", code: -2,
                userInfo: [NSLocalizedDescriptionKey: "Google returned no identity token."]
            ))
        }
    }
    #endif

    /// Turns an SDK error into something a person can act on.
    private static func message(for error: Error) -> String {
        let nsError = error as NSError
        #if canImport(GoogleSignIn)
        if nsError.domain == kGIDSignInErrorDomain {
            switch GIDSignInError.Code(rawValue: nsError.code) {
            case .hasNoAuthInKeychain:
                return "No Google account is stored on this device. Sign in again."
            case .keychain:
                return "The keychain refused to store the session."
            case .EMM:
                return "This device's management policy blocks Google sign-in."
            default:
                break
            }
        }
        #endif
        return nsError.localizedDescription
    }
}

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

#if os(iOS)
extension AuthSession {
    /// The topmost presented controller, so the Google sheet is not covered by
    /// a sheet the app already has open.
    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var controller = scene?.keyWindow?.rootViewController else { return nil }
        while let presented = controller.presentedViewController {
            controller = presented
        }
        if let navigation = controller as? UINavigationController {
            return navigation.visibleViewController ?? navigation
        }
        return controller
    }
}
#elseif os(macOS)
extension AuthSession {
    static func keyWindow() -> NSWindow? {
        NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first { $0.isVisible }
    }
}
#endif
