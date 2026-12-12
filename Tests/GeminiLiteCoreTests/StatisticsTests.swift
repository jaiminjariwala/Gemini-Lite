import XCTest
@testable import GeminiLiteCore

final class StatisticsTests: XCTestCase {
    func testBarTooltipRoundsValuesAndKeepsExtraPrecisionOnlyWhenUseful() {
        let uk = StatisticalPoint(category: "United Kingdom", series: "United Kingdom", period: "2025", value: 3.88306881625999, sourceID: "source")
        XCTAssertEqual(StatisticsPresentation.barHoverValue(uk, unit: "% annual change", among: [uk]), "3.9% annual change")
        let close = StatisticalPoint(category: "Other", series: "Other", period: "2025", value: 3.92, sourceID: "source")
        XCTAssertTrue(StatisticsPresentation.barHoverAddsContext(uk, among: [uk, close]))
        XCTAssertEqual(StatisticsPresentation.barHoverValue(uk, unit: "% annual change", among: [uk, close]), "3.88% annual change")
    }

    func testCompactLabelsUseReadableUnits() {
        XCTAssertEqual(StatisticsNumber.compact(1_800_000_000), "1.8B")
        XCTAssertEqual(StatisticsNumber.compact(19_498_039_000_000), "19.5T")
        XCTAssertEqual(StatisticsNumber.compact(-1_260_000), "-1.3M")
        XCTAssertEqual(StatisticsNumber.compact(0), "0")
    }
    func testIntentRoutingValidationAndOldConversations() throws {
        let reply = try ModelReply.decode(#"{"text":"Checking sources","diagram":null,"statisticsRequest":{"question":"Compare India and US GDP","countries":["IND","USA"],"indicators":["NY.GDP.MKTP.CD"],"startYear":2020,"endYear":2025}}"#)
        XCTAssertEqual(reply.statisticsRequest?.countries, ["IND", "USA"])
        XCTAssertThrowsError(try StatisticsRequest(question: "x", countries: ["USA/../../"], indicators: []).validated())
        XCTAssertThrowsError(try StatisticsRequest(question: "x", countries: ["USA"], indicators: ["invented"]).validated())
        XCTAssertThrowsError(try StatisticsRequest(question: "x", startYear: 2025, endYear: 2020).validated())
        let old = try JSONDecoder().decode(ChatTurn.self, from: Data(#"{"id":"00000000-0000-0000-0000-000000000001","role":"assistant","text":"Hello"}"#.utf8))
        XCTAssertNil(old.statistics)
    }
    func testSourcesAndFiniteValuesAreRequired() throws {
        let source = StatisticSource(id: "s", title: "Source", url: "https://example.org/data")
        let p = StatisticalPoint(category: "India", series: "India", period: "2025", value: 2, sourceID: "s")
        var s = StatisticsSnapshot(title: "Test", summary: "Test", sources: [source], charts: [.init(id: "c", title: "GDP", unit: "USD", points: [p])])
        XCTAssertNoThrow(try s.validated())
        s.charts[0].points[0].sourceID = "missing"; XCTAssertThrowsError(try s.validated())
        s.charts[0].points[0].sourceID = "s"; s.charts[0].points[0].value = .nan; XCTAssertThrowsError(try s.validated())
        s.charts[0].points[0].value = 2; s.sources[0].url = "javascript:alert(1)"; XCTAssertThrowsError(try s.validated())
    }
    func testLatestComparisonKeepsActualDatesAndMissingValues() {
        let points: [StatisticalPoint] = [.init(category: "India", series: "India", period: "2023", value: 2, sourceID: "s"), .init(category: "India", series: "India", period: "2025", value: 4, sourceID: "s"), .init(category: "USA", series: "USA", period: "2024", value: 8, sourceID: "s")]
        let chart = StatisticalChart(id: "c", title: "GDP", unit: "USD", points: points)
        XCTAssertEqual(chart.comparison(period: nil, included: ["India", "USA"]).map(\.period), ["2024", "2025"])
        XCTAssertEqual(chart.comparison(period: "2025", included: ["India", "USA"]).count, 1)
    }
    func testChartChoiceAndContextualBarHover() {
        let points = ["United States", "South Korea", "China", "India", "Japan", "Germany", "Canada", "Brazil"].enumerated().flatMap { index, name in
            [2015, 2024].map { year in
                StatisticalPoint(category: name, series: name, period: String(year),
                    value: Double(index * 200 + year), sourceID: "s")
            }
        }
        let chart = StatisticalChart(id: "gdp", title: "GDP", unit: "USD", points: points)
        let trend = StatisticsRequest(question: "Compare GDP and population over the last 10 years")
        XCTAssertEqual(StatisticsPresentation.preferredKind(for: chart, request: trend), .line)
        XCTAssertTrue(StatisticsPresentation.insight(for: chart, points: points, kind: .line)!.contains("2015–2024"))
        let ranking = StatisticsRequest(question: "Compare the latest GDP")
        XCTAssertEqual(StatisticsPresentation.preferredKind(for: chart, request: ranking), .bar)
        var latest = chart.comparison(period: nil, included: Set(chart.series))
        XCTAssertTrue(StatisticsPresentation.usesHorizontalBars(latest))
        XCTAssertTrue(latest.allSatisfy { !StatisticsPresentation.barHoverAddsContext($0, among: latest) })
        latest[0].status = "forecast"
        XCTAssertTrue(StatisticsPresentation.barHoverAddsContext(latest[0], among: latest))
        latest[1].period = "2023"
        XCTAssertTrue(StatisticsPresentation.barHoverAddsContext(latest[1], among: latest))
        let single = StatisticalChart(id: "gdp", title: "GDP", unit: "USD", points: points.filter { $0.series == "India" })
        XCTAssertFalse(StatisticsPresentation.shouldShowChart(single, request: ranking))
        XCTAssertFalse(StatisticsPresentation.shouldShowChart(chart, request: .init(question: "Compare values", showChart: false)))
        XCTAssertTrue(StatisticsPresentation.shouldShowChart(single, request: trend))
    }

    func testWorldBankUsesTransportAndOmitsNulls() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [StatisticsStub.self]
        let result = try await StatisticsClient.worldBank(.init(question: "GDP", countries: ["IND", "USA"], indicators: ["NY.GDP.MKTP.CD"]), session: URLSession(configuration: config))
        XCTAssertEqual(result.charts[0].points.count, 2)
        XCTAssertEqual(result.charts[0].points.map(\.value), [100, 200])
        XCTAssertEqual(result.sources[0].updated, "2026-12-01")
        XCTAssertTrue(result.csv.contains("https://data.worldbank.org/indicator/NY.GDP.MKTP.CD"))
        XCTAssertTrue(result.notes!.contains("lag"))
    }
}
private final class StatisticsStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let text = #"[{"page":1,"pages":1,"lastupdated":"2026-12-01"},[{"country":{"value":"India"},"date":"2025","value":100},{"country":{"value":"USA"},"date":"2025","value":200},{"country":{"value":"India"},"date":"2026","value":null}]]"#
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
