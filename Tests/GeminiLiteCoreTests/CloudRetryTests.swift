import XCTest
@testable import GeminiLiteCore

final class CloudRetryTests: XCTestCase {
    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [ServiceRetryStub.self]
        return URLSession(configuration: config)
    }
    private func endpoint(_ mode: String) -> String { "https://example.invalid/\(mode)/\(UUID().uuidString)" }
    private func complete(_ endpoint: String, session: URLSession) async throws -> ModelReply {
        try await CloudClient.complete(connection: .init(endpoint: endpoint, model: "test"), token: "test", turns: [], context: "", diagram: .init(), session: session)
    }
    func testRecoversAfterServiceUnavailable() async throws {
        let url = endpoint("recover"), session = session(); defer { session.invalidateAndCancel() }
        let reply = try await complete(url, session: session)
        XCTAssertEqual(reply.text, "Recovered")
        XCTAssertEqual(ServiceRetryStub.state.count(url), 2)
    }
    func testStopsAfterTwoRetriesAndDoesNotRetryOtherFailures() async throws {
        let session = session(); defer { session.invalidateAndCancel() }
        for (mode, count, code) in [("exhaust", 3, 503), ("auth", 1, 401), ("quota", 1, 429), ("long", 1, 503)] {
            let url = endpoint(mode)
            do { _ = try await complete(url, session: session); XCTFail("Expected failure") }
            catch CoreError.provider(let status) { XCTAssertEqual(status, code) }
            XCTAssertEqual(ServiceRetryStub.state.count(url), count)
        }
        let description = try XCTUnwrap(CoreError.provider(503).errorDescription)
        XCTAssertTrue(description.contains("temporarily unavailable"))
        XCTAssertFalse(description.contains("credentials"))
    }
    func testCancellationDuringBackoffStopsRetries() async throws {
        let url = endpoint("cancel"), session = session(); defer { session.invalidateAndCancel() }
        let task = Task { try await CloudClient.complete(connection: .init(endpoint: url, model: "test"), token: "test", turns: [], context: "", diagram: .init(), session: session) }
        for _ in 0..<100 where ServiceRetryStub.state.count(url) == 0 { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError { }
        XCTAssertEqual(ServiceRetryStub.state.count(url), 1)
    }
    func testRetryAfterDatesAndBoundedBackoff() throws {
        let date = Date(timeIntervalSince1970: 0)
        let dateResponse = try XCTUnwrap(HTTPURLResponse(url: URL(string: "https://example.invalid")!, statusCode: 503, httpVersion: nil, headerFields: ["Retry-After": "Thu, 01 Jan 1970 00:00:10 GMT"]))
        XCTAssertEqual(CloudClient.serviceRetryDelay(dateResponse, attempt: 0, now: date), 10)
        XCTAssertNil(CloudClient.serviceRetryDelay(dateResponse, attempt: 2, now: date))
        let plain = try XCTUnwrap(HTTPURLResponse(url: URL(string: "https://example.invalid")!, statusCode: 503, httpVersion: nil, headerFields: nil))
        XCTAssertTrue((1...1.25).contains(CloudClient.serviceRetryDelay(plain, attempt: 0)!))
        XCTAssertTrue((2...2.25).contains(CloudClient.serviceRetryDelay(plain, attempt: 1)!))
    }
}
private final class ServiceRetryState: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    func next(_ url: String) -> Int { lock.withLock { counts[url, default: 0] += 1; return counts[url]! } }
    func count(_ url: String) -> Int { lock.withLock { counts[url, default: 0] } }
}
private final class ServiceRetryStub: URLProtocol, @unchecked Sendable {
    static let state = ServiceRetryState()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "example.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, count = Self.state.next(url.absoluteString), mode = url.pathComponents.dropFirst().first
        let status = mode == "auth" ? 401 : mode == "quota" ? 429 : mode == "recover" && count > 1 ? 200 : 503
        let retry = mode == "long" ? "120" : mode == "cancel" ? "10" : "0"
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Retry-After": retry])!
        let data = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": "{\"text\":\"Recovered\",\"diagram\":null}"]]]])
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
