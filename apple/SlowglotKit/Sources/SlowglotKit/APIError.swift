import Foundation

/// Everything the network layer can fail with, in terms the UI can act on.
public enum APIError: Error, LocalizedError, Sendable {
    /// 401 — the token is missing or expired. The caller should sign in again.
    case unauthorized(String?)
    /// 403 with a reason — the account is banned from translating.
    case banned(BanStatus)
    /// Any other non-2xx answer, with the server's own message when it sent one.
    case server(status: Int, message: String)
    /// No answer at all: offline, DNS, timeout.
    case transport(String)
    /// The body did not match the contract.
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .unauthorized(let message):
            return message?.isEmpty == false ? message : "Your session has expired. Sign in again."
        case .banned(let status):
            return status.reason?.isEmpty == false
                ? "Your account is suspended: \(status.reason!)"
                : "Your account is suspended."
        case .server(let status, let message):
            return message.isEmpty ? "The server answered \(status)." : message
        case .transport(let message):
            return message.isEmpty ? "Could not reach the server." : message
        case .decoding(let message):
            return "Unexpected answer from the server: \(message)"
        }
    }

    /// `true` for conditions worth retrying with the same token.
    public var isRetryable: Bool {
        switch self {
        case .transport: return true
        case .server(let status, _): return status >= 500
        default: return false
        }
    }

    /// `true` when signing in again is the only way forward.
    public var requiresSignIn: Bool {
        if case .unauthorized = self { return true }
        return false
    }
}

/// Server error body: `{ "error": "...", "reason": "...", "warningMessage": "...", "expiresAt": "..." }`.
struct ErrorBody: Decodable {
    let error: String?
    let reason: String?
    let warningMessage: String?
    let expiresAt: String?
}
