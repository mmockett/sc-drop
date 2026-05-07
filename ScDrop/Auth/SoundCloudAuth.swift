import Foundation
import AuthenticationServices
import AppKit
import CryptoKit

/// Handles the SoundCloud OAuth 2.1 (PKCE) authorization-code flow and keeps a
/// fresh access token available for the rest of the app. Tokens at rest live
/// in the Keychain via `KeychainStore`.
@MainActor
final class SoundCloudAuth: NSObject, ObservableObject {
    static let shared = SoundCloudAuth()

    enum AuthError: LocalizedError {
        case missingConfig(String)
        case userCancelled
        case invalidCallback
        case stateMismatch
        case noCodeReturned
        case tokenRequestFailed(status: Int, body: String)
        case notAuthenticated

        var errorDescription: String? {
            switch self {
            case .missingConfig(let key):
                return "Missing build setting: \(key). Did you copy Secrets.example.xcconfig to Secrets.xcconfig?"
            case .userCancelled:
                return "Sign-in was cancelled."
            case .invalidCallback:
                return "The sign-in callback URL was malformed."
            case .stateMismatch:
                return "OAuth state did not match. Try signing in again."
            case .noCodeReturned:
                return "SoundCloud did not return an authorization code."
            case .tokenRequestFailed(let status, let body):
                return "Token request failed (\(status)): \(body)"
            case .notAuthenticated:
                return "You are not signed in to SoundCloud."
            }
        }
    }

    private static let authorizeURL = URL(string: "https://secure.soundcloud.com/authorize")!
    private static let tokenURL = URL(string: "https://secure.soundcloud.com/oauth/token")!

    @Published private(set) var isAuthenticated: Bool = false

    private var session: ASWebAuthenticationSession?

    private struct Config {
        let clientID: String
        let clientSecret: String
        let redirectURI: String
        let redirectScheme: String
    }

    private func loadConfig() throws -> Config {
        let info = Bundle.main.infoDictionary ?? [:]
        func read(_ key: String) throws -> String {
            let value = (info[key] as? String) ?? ""
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.contains("your_client_id_here"), !trimmed.contains("your_client_secret_here") else {
                throw AuthError.missingConfig(key)
            }
            return trimmed
        }
        return Config(
            clientID: try read("SCClientID"),
            clientSecret: try read("SCClientSecret"),
            redirectURI: try read("SCRedirectURI"),
            redirectScheme: try read("SCRedirectScheme")
        )
    }

    func bootstrap() {
        if let tokens = try? KeychainStore.loadTokens(), tokens.refreshToken != nil {
            isAuthenticated = true
        } else {
            isAuthenticated = false
        }
    }

    func signOut() {
        try? KeychainStore.clearTokens()
        isAuthenticated = false
    }

    /// Performs the full PKCE authorization flow and stores tokens in the Keychain.
    func startAuthorization() async throws {
        let config = try loadConfig()

        let verifier = Self.pkceVerifier()
        let challenge = Self.pkceChallenge(verifier: verifier)
        let state = Self.randomState()

        var components = URLComponents(url: Self.authorizeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state)
        ]

        guard let authURL = components.url else {
            throw AuthError.invalidCallback
        }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: config.redirectScheme
            ) { url, error in
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: AuthError.userCancelled)
                    return
                }
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let url else {
                    continuation.resume(throwing: AuthError.invalidCallback)
                    return
                }
                continuation.resume(returning: url)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() {
                continuation.resume(throwing: AuthError.invalidCallback)
            }
        }

        guard
            let cb = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
            let returnedState = cb.queryItems?.first(where: { $0.name == "state" })?.value,
            returnedState == state
        else {
            throw AuthError.stateMismatch
        }

        guard let code = cb.queryItems?.first(where: { $0.name == "code" })?.value else {
            throw AuthError.noCodeReturned
        }

        let tokens = try await exchangeCode(code: code, verifier: verifier, config: config)
        try KeychainStore.saveTokens(tokens)
        isAuthenticated = true
    }

    /// Returns a non-expired access token, refreshing if needed. Throws if the
    /// user is not signed in or if a refresh fails (in which case the caller
    /// should prompt the user to re-auth).
    func validAccessToken() async throws -> String {
        guard var tokens = try KeychainStore.loadTokens() else {
            throw AuthError.notAuthenticated
        }
        if tokens.isExpired, let refresh = tokens.refreshToken {
            let config = try loadConfig()
            tokens = try await refreshAccessToken(refreshToken: refresh, config: config)
            try KeychainStore.saveTokens(tokens)
        }
        return tokens.accessToken
    }

    /// Forces a refresh on demand (e.g. after a 401 from the API).
    func forceRefresh() async throws -> String {
        guard let tokens = try KeychainStore.loadTokens(), let refresh = tokens.refreshToken else {
            throw AuthError.notAuthenticated
        }
        let config = try loadConfig()
        let new = try await refreshAccessToken(refreshToken: refresh, config: config)
        try KeychainStore.saveTokens(new)
        return new.accessToken
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int?
        let token_type: String?
    }

    private func exchangeCode(code: String, verifier: String, config: Config) async throws -> KeychainStore.TokenSet {
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formEncode([
            "grant_type": "authorization_code",
            "client_id": config.clientID,
            "client_secret": config.clientSecret,
            "code": code,
            "code_verifier": verifier,
            "redirect_uri": config.redirectURI
        ])
        return try await performTokenRequest(request)
    }

    private func refreshAccessToken(refreshToken: String, config: Config) async throws -> KeychainStore.TokenSet {
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formEncode([
            "grant_type": "refresh_token",
            "client_id": config.clientID,
            "client_secret": config.clientSecret,
            "refresh_token": refreshToken
        ])
        let new = try await performTokenRequest(request)
        return KeychainStore.TokenSet(
            accessToken: new.accessToken,
            refreshToken: new.refreshToken ?? refreshToken,
            expiresAt: new.expiresAt
        )
    }

    private func performTokenRequest(_ request: URLRequest) async throws -> KeychainStore.TokenSet {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AuthError.tokenRequestFailed(status: -1, body: "no http response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AuthError.tokenRequestFailed(status: http.statusCode, body: body)
        }
        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        let ttl = TimeInterval(decoded.expires_in ?? 3600)
        return KeychainStore.TokenSet(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token,
            expiresAt: Date().addingTimeInterval(ttl)
        )
    }

    private static func formEncode(_ params: [String: String]) -> Data {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        let pairs = params.map { key, value -> String in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }
        return pairs.joined(separator: "&").data(using: .utf8) ?? Data()
    }

    private static func pkceVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncoded()
    }

    private static func pkceChallenge(verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncoded()
    }

    private static func randomState() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncoded()
    }
}

extension SoundCloudAuth: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow
            ?? NSApplication.shared.windows.first
            ?? NSWindow()
    }
}

private extension Data {
    func base64URLEncoded() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
