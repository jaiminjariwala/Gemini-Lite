import XCTest
@testable import GeminiLiteCore

final class GeminiRoutingTests: XCTestCase {
    func testModelFallbackAndHardLimits() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GeminiRoutingStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        for (mode, expectedModels, expectedError) in [
            ("busy", ["gemini-3.5-flash-lite", "gemini-3.5-flash-lite", "gemini-4-hydrogen"], nil),
            ("model", ["gemini-3.5-flash-lite", "gemini-4-hydrogen"], nil),
            ("billing", ["gemini-3.5-flash-lite"], GeminiRequestError.sharedQuota),
            ("search", ["gemini-3.5-flash-lite"], GeminiRequestError.groundingQuota),
            ("unknown", ["gemini-3.5-flash-lite"], GeminiRequestError.unknownQuota)
        ] {
            let token = mode + "-" + UUID().uuidString
            do {
                let reply = try await CloudClient.complete(connection: .init(model: "gemini-2.5-flash"), token: token, turns: [], context: "", diagram: .init(), session: session)
                XCTAssertNil(expectedError)
                XCTAssertEqual(reply.text, "Recovered")
            } catch let failure as GeminiRequestError {
                XCTAssertEqual(failure, expectedError)
            }
            XCTAssertEqual(GeminiRoutingStub.record.models(for: token), expectedModels)
        }
    }

    func testDirectWeatherAndStatisticsRecognizeStandalonePrompts() throws {
        let weather = try XCTUnwrap(LocalDataRequest.reply(for: "What’s the weather in Toronto tomorrow?")?.weatherRequest)
        XCTAssertEqual(weather.location, "Toronto")
        XCTAssertEqual(weather.dayOffset, 1)
        XCTAssertNil(LocalDataRequest.reply(for: "What's the weather there tomorrow?"))
        XCTAssertNil(LocalDataRequest.reply(for: "Weather in Paris and London"))

        let date = Date(timeIntervalSince1970: 1_772_323_200)
        let comparison = try XCTUnwrap(LocalDataRequest.reply(for: "Compare India, China, and USA GDP and population over the last 10 years.", now: date)?.statisticsRequest)
        XCTAssertEqual(comparison.countries, ["IND", "CHN", "USA"])
        XCTAssertEqual(comparison.indicators, ["NY.GDP.MKTP.CD", "SP.POP.TOTL"])
        XCTAssertEqual(comparison.startYear, 2016)
        XCTAssertEqual(comparison.endYear, 2025)
        XCTAssertNil(LocalDataRequest.reply(for: "Compare India and China GDP using IMF forecasts"))
        XCTAssertNil(LocalDataRequest.reply(for: "Compare India and Singapore GDP"))
    }
}

private final class GeminiRoutingRecord: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [String: [String]] = [:]

    func append(_ model: String, for token: String) -> Int {
        lock.withLock {
            requests[token, default: []].append(model)
            return requests[token, default: []].count
        }
    }

    func models(for token: String) -> [String] { lock.withLock { requests[token] ?? [] } }
}

private final class GeminiRoutingStub: URLProtocol, @unchecked Sendable {
    static let record = GeminiRoutingRecord()

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "generativelanguage.googleapis.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let token = String((request.value(forHTTPHeaderField: "Authorization") ?? "").dropFirst("Bearer ".count))
        let body = request.httpBody ?? streamedBody()
        let payload = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        let model = payload?["model"] as? String ?? ""
        let count = Self.record.append(model, for: token)
        let mode = token.split(separator: "-").first
        let message: String
        switch mode {
        case "model":
            message = "Quota exceeded for metric: generativelanguage.googleapis.com/generate_content_free_tier_requests, limit: 20, model: gemini-3.5-flash-lite"
        case "billing": message = "Project billing limit reached"
        case "search": message = "Google Search grounding quota exhausted"
        default: message = "Resource exhausted"
        }
        let success = (mode == "busy" && count == 3) || (mode == "model" && count == 2)
        let status = success ? 200 : mode == "busy" ? 503 : 429
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Retry-After": "0"])!
        let envelope: [String: Any] = success ? ["choices": [["message": ["content": "Recovered"]]]] : ["error": ["message": message]]
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: envelope))
        client?.urlProtocolDidFinishLoading(self)
    }

    private func streamedBody() -> Data {
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    override func stopLoading() {}
}
