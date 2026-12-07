import XCTest
@testable import GeminiLiteCore

final class AccountTests: XCTestCase {
    private func transport() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AccountStub.self]
        return URLSession(configuration: config)
    }
    func testGoogleHandoffAndSession() async throws {
        let backend = try AccountBackend("https://google.invalid")
        let session = transport()
        let handoff = try await AccountClient.start(.google, backend: backend, session: session)
        XCTAssertEqual(try handoff.browserURL(for: .google).host, "accounts.google.com")
        let polled = try await AccountClient.poll(.google, handoff: handoff, backend: backend, session: session)
        let result = try XCTUnwrap(polled)
        XCTAssertEqual(result.user.id, "google_1")
        XCTAssertEqual(result.sessionToken, "app-session")
        let profile = try await AccountClient.profile(backend: backend, token: result.sessionToken, session: session)
        XCTAssertEqual(profile.displayName, "Example User")
        XCTAssertEqual(profile.avatarURL, "https://example.com/avatar.png")
        XCTAssertEqual(result.user.avatarURL, profile.avatarURL)
    }
    func testGitHubTokenIsExchangedForAppSession() async throws {
        let backend = try AccountBackend("https://github.invalid")
        let session = transport()
        let handoff = try await AccountClient.start(.github, backend: backend, session: session)
        let polled = try await AccountClient.poll(.github, handoff: handoff, backend: backend, session: session)
        let result = try XCTUnwrap(polled)
        XCTAssertEqual(result.user.id, "gh_1")
        let saved = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        XCTAssertTrue(saved.contains("app-session"))
        XCTAssertFalse(saved.contains("provider-token"))
    }
    func testPendingAndExpiredLogin() async throws {
        let session = transport()
        let backend = try AccountBackend("https://pending.invalid")
        let handoff = try await AccountClient.start(.google, backend: backend, session: session)
        let result = try await AccountClient.poll(.google, handoff: handoff, backend: backend, session: session)
        XCTAssertNil(result)
        let expired = Data(#"{"session_token":"old","expires_at":"2020-01-01T00:00:00Z","user":{"id":"google_1"}}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(AccountSession.self, from: expired).validated())
    }
    func testRejectsUnsafeBackendAndBrowserRedirects() throws {
        for url in ["http://example.com", "https://user:secret@example.com", "https://example.com?token=secret", "file:///tmp"] {
            XCTAssertThrowsError(try AccountBackend(url))
        }
        XCTAssertNoThrow(try AccountBackend("http://127.0.0.1:8787"))
        for url in ["https://attacker.example/o/oauth2/v2/auth?state=s", "https://accounts.google.com/o/oauth2/v2/auth?state=wrong&code_challenge=h&code_challenge_method=S256", "https://accounts.google.com/o/oauth2/v2/auth?state=s"] {
            let data = try JSONSerialization.data(withJSONObject: ["authorization_url": url, "state": "s", "poll_token": "p"])
            let handoff = try JSONDecoder().decode(AccountHandoff.self, from: data)
            XCTAssertThrowsError(try handoff.browserURL(for: .google))
        }
    }
}
private final class AccountStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        let github = request.url!.host == "github.invalid"
        var status = 200
        var value: [String: Any]
        if path.hasSuffix("/start") {
            let origin = github ? "https://github.com/login/oauth/authorize" : "https://accounts.google.com/o/oauth2/v2/auth"
            value = ["authorization_url": origin + "?state=state-one&code_challenge=hash&code_challenge_method=S256", "state": "state-one", "poll_token": "handoff-secret"]
        } else if request.url!.host == "pending.invalid" {
            status = 202; value = ["status": "pending"]
        } else if github && path.hasSuffix("/poll") {
            value = ["access_token": "provider-token"]
        } else {
            let user: [String: Any] = ["id": github ? "gh_1" : "google_1", "name": "Example User", "email": "example@example.com", "avatar_url": "https://example.com/avatar.png"]
            value = ["session_token": "app-session", "expires_at": "2099-01-01T00:00:00.123456Z", "user": user]
            if path == "/v1/auth/github" {
                var bytes = request.httpBody
                if bytes == nil, let stream = request.httpBodyStream {
                    stream.open(); defer { stream.close() }
                    var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
                    while stream.hasBytesAvailable {
                        let count = stream.read(&buffer, maxLength: buffer.count)
                        if count <= 0 { break }; data.append(contentsOf: buffer.prefix(count))
                    }
                    bytes = data
                }
                let body = bytes.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }
                if body?["access_token"] != "provider-token" { status = 400 }
            }
            if path == "/v1/me", request.value(forHTTPHeaderField: "Authorization") != "Bearer app-session" { status = 401 }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: value))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
