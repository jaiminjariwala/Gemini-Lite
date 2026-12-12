import XCTest
@testable import GeminiLiteCore

final class GroundedStatisticsTests: XCTestCase {
    private func session() -> URLSession { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [GroundedStatisticsProtocol.self]; return URLSession(configuration: c) }
    func testGroundedExtractionKeepsSourcesEvidenceAndSuggestions() async throws {
        let result = try await StatisticsClient.fetch(.init(question: "Compare city populations"), connection: .init(model: "mock-valid"), token: "test-key", session: session())
        XCTAssertEqual(result.charts.first?.points.first?.value, 10)
        XCTAssertEqual(result.sources.first?.url, "https://example.org/population")
        XCTAssertNotNil(result.searchSuggestionsHTML)
        XCTAssertEqual(result.charts.first?.points.first?.evidence, "The city had 10 million people in 2025.")
    }
    func testUnsupportedQuoteAndInventedNumbersFailClosed() async throws {
        for model in ["mock-fake-number", "mock-fake-evidence"] {
            do { _ = try await StatisticsClient.fetch(.init(question: "Compare city populations"), connection: .init(model: model), token: "test-key", session: session()); XCTFail("Unverified values must be rejected") }
            catch { XCTAssertTrue(error is StatisticsError) }
        }
        XCTAssertTrue(StatisticsClient.evidenceContains(1234.5, in: "1,234.5 million"))
        XCTAssertFalse(StatisticsClient.evidenceContains(99, in: "10 million in 2025"))
    }
    func testTreemapAreasAreProportionalAndStayInsideFrame() {
        let p = [60.0, 30, 10].enumerated().map { StatisticalPoint(category: "c\($0)", series: "c\($0)", period: "2025", value: $1, sourceID: "s") }
        let tiles = StatisticalTreemap.layout(p, width: 500, height: 300)
        XCTAssertEqual(tiles.count, 3)
        XCTAssertEqual(tiles.reduce(0) { $0 + $1.width * $1.height }, 150_000, accuracy: 0.001)
        for tile in tiles {
            XCTAssertEqual(tile.width * tile.height / 150_000, tile.point.value / 100, accuracy: 0.0001)
            XCTAssertLessThanOrEqual(tile.x + tile.width, 500.001); XCTAssertLessThanOrEqual(tile.y + tile.height, 300.001)
        }
    }
}
private final class GroundedStatisticsProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let passage = "The city had 10 million people in 2025."
        let payload: [String: Any]
        if body["tools"] != nil {
            payload = ["candidates": [["content": ["parts": [["text": passage]]], "groundingMetadata": ["groundingChunks": [["web": ["uri": "https://example.org/population", "title": "Official population data"]]], "groundingSupports": [["segment": ["text": passage], "groundingChunkIndices": [0]]], "searchEntryPoint": ["renderedContent": "<div>Google Search suggestions</div>"]]]]]
        } else {
            let path = request.url!.path
            let point: [String: Any] = ["category": "City", "series": "City", "period": "2025", "value": path.contains("fake-number") ? 99 : 10, "sourceID": "s0", "evidence": path.contains("fake-evidence") ? "Invented quote 10 million." : passage, "status": "reported"]
            let extraction: [String: Any] = ["title": "Population", "summary": "City population", "charts": [["id": "city", "title": "Population", "unit": "million people", "kind": "bar", "points": [point]]]]
            let content = String(decoding: try! JSONSerialization.data(withJSONObject: extraction), as: UTF8.self)
            payload = ["candidates": [["content": ["parts": [["text": content]]]]]]
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: payload)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
