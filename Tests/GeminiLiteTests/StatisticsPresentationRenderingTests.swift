import AppKit
import SwiftUI
import XCTest
import GeminiLiteCore
@testable import GeminiLite

final class StatisticsPresentationRenderingTests: XCTestCase {
    @MainActor func testEightCountriesAndSingleValueRender() async throws {
        let countries = ["United States", "United Kingdom", "China", "Germany", "India", "South Korea", "Japan", "Brazil"]
        let source = StatisticSource(id: "fixture", title: "Test observations", url: "https://example.org")
        let points = countries.enumerated().flatMap { index, country in
            (2015...2024).map { year in
                StatisticalPoint(category: country, series: country, period: String(year),
                    value: Double((index + 2) * (year - 2010)) * 100_000_000_000, sourceID: source.id)
            }
        }
        let chart = StatisticalChart(id: "gdp", title: "GDP", unit: "current US$", points: points)
        let single = StatisticalChart(id: "gdp", title: "GDP", unit: "current US$",
            points: points.filter { $0.series == "India" })
        let queries = [
            ("trend-eight", "Compare GDP of eight countries over the last 10 years", chart),
            ("rank-eight", "What is the latest GDP of these eight countries?", chart),
            ("single-value", "How big is India's economy right now?", single)
        ]
        for (name, question, chart) in queries {
            let snapshot = StatisticsSnapshot(title: "GDP fixture", summary: "", sources: [source],
                charts: [chart], request: .init(question: question))
            let renderer = ImageRenderer(content: StatisticsCard(snapshot: snapshot).frame(width: 520).padding(12)
                .background(Color.white).environment(\.colorScheme, .light))
            if ProcessInfo.processInfo.environment["GEMINI_STATS_PREVIEW_DIR"] != nil {
                _ = renderer.cgImage
                try await Task.sleep(for: .seconds(1.3))
            }
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 544)
            if name == "single-value" { XCTAssertLessThan(image.height, 200) }
            else { XCTAssertGreaterThan(image.height, 340) }
            if let directory = ProcessInfo.processInfo.environment["GEMINI_STATS_PREVIEW_DIR"] {
                let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
            }
        }
    }
}
