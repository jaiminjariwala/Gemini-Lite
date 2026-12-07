import Foundation

public enum AccountProvider: String, Codable, Sendable, CaseIterable {
    case google, github
    public var title: String { self == .google ? "Google" : "GitHub" }
}
public struct AccountUser: Codable, Equatable, Sendable {
    public var id: String
    public var name: String?
    public var login: String?
    public var email: String?
    public var avatarURL: String? = nil
    enum CodingKeys: String, CodingKey { case id, name, login, email; case avatarURL = "avatar_url" }
    public var displayName: String {
        [name, login, email].compactMap { $0 }.first { !$0.isEmpty } ?? "Account"
    }
}
public struct AccountSession: Codable, Sendable {
    public var sessionToken: String
    public var expiresAt: String
    public var user: AccountUser
    enum CodingKeys: String, CodingKey { case sessionToken = "session_token", expiresAt = "expires_at", user }
    public var expiration: Date? {
        let fractional = ISO8601DateFormatter(); fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: expiresAt) ?? ISO8601DateFormatter().date(from: expiresAt)
    }
    public func validated(provider: AccountProvider? = nil) throws -> Self {
        guard !sessionToken.isEmpty, sessionToken.utf8.count < 16_384,
              let date = expiration, date > Date(), !user.id.isEmpty else { throw AccountError.invalidSession }
        if provider == .google, !user.id.hasPrefix("google_") { throw AccountError.invalidSession }
        if provider == .github, !user.id.hasPrefix("gh_") { throw AccountError.invalidSession }
        return self
    }
}
public struct AccountBackend: Equatable, Sendable {
    public let url: URL
    public init(_ address: String) throws {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host)) else { throw AccountError.invalidBackend }
        self.url = url
    }
    public var key: String { url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
    public func endpoint(_ path: String) -> URL { url.appendingPathComponent(path) }
}
public struct AccountHandoff: Decodable, Sendable {
    public let authorizationURL: String
    public let state: String
    public let pollToken: String
    enum CodingKeys: String, CodingKey { case authorizationURL = "authorization_url", state, pollToken = "poll_token" }
    public func browserURL(for provider: AccountProvider) throws -> URL {
        guard let url = URL(string: authorizationURL), url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, url.fragment == nil,
              url.host == (provider == .google ? "accounts.google.com" : "github.com"),
              url.path == (provider == .google ? "/o/oauth2/v2/auth" : "/login/oauth/authorize"),
              !state.isEmpty, !pollToken.isEmpty,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.filter({ $0.name == "state" }).count == 1,
              items.first(where: { $0.name == "state" })?.value == state,
              items.first(where: { $0.name == "code_challenge_method" })?.value == "S256",
              !(items.first(where: { $0.name == "code_challenge" })?.value ?? "").isEmpty else { throw AccountError.invalidHandoff }
        return url
    }
}
public enum AccountError: LocalizedError {
    case invalidBackend, invalidHandoff, invalidSession, unavailable(Int), signedOut, timeout
    public var errorDescription: String? {
        switch self {
        case .invalidBackend: "Use an HTTPS account backend URL, or HTTP on localhost for development."
        case .invalidHandoff: "The server returned an invalid sign-in handoff. No browser page was opened."
        case .invalidSession: "The sign-in session is invalid or expired. Please sign in again."
        case .unavailable(let status): status == 503 ? "This sign-in provider is not configured on the account server." : "The account server could not complete sign-in (HTTP \(status)). Please retry."
        case .signedOut: "Your session expired. Please sign in again."
        case .timeout: "Sign-in expired. Please try again."
        }
    }
}
public enum AccountClient {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    }
    private static let network = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    private static func request(_ backend: AccountBackend, path: String, body: [String: String]? = nil, token: String? = nil, session: URLSession?) async throws -> (Data, Int) {
        var request = URLRequest(url: backend.endpoint(path)); request.timeoutInterval = 45
        request.httpMethod = body == nil ? "GET" : "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await (session ?? network).data(for: request)
        guard let http = response as? HTTPURLResponse, data.count < 256_000 else { throw AccountError.invalidSession }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 { throw AccountError.signedOut }
            throw AccountError.unavailable(http.statusCode)
        }
        return (data, http.statusCode)
    }
    public static func start(_ provider: AccountProvider, backend: AccountBackend, session: URLSession? = nil) async throws -> AccountHandoff {
        let (data, _) = try await request(backend, path: "v1/auth/\(provider.rawValue)/start", body: [:], session: session)
        let result = try JSONDecoder().decode(AccountHandoff.self, from: data)
        _ = try result.browserURL(for: provider)
        return result
    }
    public static func poll(_ provider: AccountProvider, handoff: AccountHandoff, backend: AccountBackend, session: URLSession? = nil) async throws -> AccountSession? {
        let (data, status) = try await request(backend, path: "v1/auth/\(provider.rawValue)/poll", body: ["state": handoff.state, "poll_token": handoff.pollToken], session: session)
        if status == 202 { return nil }
        if provider == .github {
            struct GitHubToken: Decodable { let access_token: String }
            let token = try JSONDecoder().decode(GitHubToken.self, from: data).access_token
            guard !token.isEmpty else { throw AccountError.invalidSession }
            let (exchanged, _) = try await request(backend, path: "v1/auth/github", body: ["access_token": token], session: session)
            return try JSONDecoder().decode(AccountSession.self, from: exchanged).validated(provider: provider)
        }
        return try JSONDecoder().decode(AccountSession.self, from: data).validated(provider: provider)
    }
    public static func profile(backend: AccountBackend, token: String, session: URLSession? = nil) async throws -> AccountUser {
        let (data, _) = try await request(backend, path: "v1/me", token: token, session: session)
        struct Profile: Decodable { let user: AccountUser }
        let user = try JSONDecoder().decode(Profile.self, from: data).user
        guard !user.id.isEmpty else { throw AccountError.invalidSession }
        return user
    }
}
