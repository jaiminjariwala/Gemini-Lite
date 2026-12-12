import XCTest
import SwiftUI
import AppKit
import GeminiLiteCore
@testable import GeminiLite

@MainActor final class StatisticsIntegrationTests: XCTestCase {
    func testLiveRoutingRetrievalAndPreviewWhenRequested() async throws {
        guard ProcessInfo.processInfo.environment["GEMINI_LITE_LIVE_STATS"] == "1" else { throw XCTSkip("Explicit live-provider check only") }
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CodexLiteNative/workspace.json")
        let saved = try JSONDecoder().decode(SavedWorkspace.self, from: Data(contentsOf: url))
        let host = try XCTUnwrap(try saved.connection.url().host)
        let token = await Task.detached { Credentials.read(host: host) }.value
        guard !token.isEmpty else { throw XCTSkip("Saved API key is locked or unavailable without interaction") }
        let reply = try await CloudClient.complete(connection: saved.connection, token: token, turns: [.init(role: "user", text: "Compare India, USA and China GDP and population over the last 10 years. Use the latest published observations and show interactive charts.")], context: "", diagram: .init())
        let request = try XCTUnwrap(reply.statisticsRequest)
        XCTAssertEqual(Set(request.countries), ["IND", "USA", "CHN"])
        let snapshot = try await StatisticsClient.fetch(request, connection: saved.connection, token: token)
        XCTAssertFalse(snapshot.charts.isEmpty); XCTAssertTrue(snapshot.charts.allSatisfy { !$0.points.isEmpty })
        try JSONEncoder().encode(snapshot).write(to: URL(fileURLWithPath: "/tmp/gemini-live-statistics.json"))
        let content = StatisticsCard(snapshot: snapshot).frame(width: 540).padding(20).background(Design.background)
        let renderer = ImageRenderer(content: content); renderer.scale = 2
        if let cg = renderer.cgImage, let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) { try data.write(to: URL(fileURLWithPath: "/tmp/gemini-live-statistics.png")) }
        print("LIVE_STATS_OK charts=\(snapshot.charts.count) points=\(snapshot.charts.reduce(0) { $0 + $1.points.count })")
        let general = try await StatisticsClient.fetch(.init(question: "Compare the published 2025 populations of Tokyo, Delhi and Shanghai urban agglomerations from the UN World Urbanization Prospects 2025. Use one consistent population definition and include sources."), connection: saved.connection, token: token)
        XCTAssertTrue(general.charts.flatMap(\.points).allSatisfy { $0.evidence != nil })
        XCTAssertFalse(general.sources.isEmpty)
        try JSONEncoder().encode(general).write(to: URL(fileURLWithPath: "/tmp/gemini-grounded-statistics.json"))
        print("LIVE_GROUNDED_STATS_OK sources=\(general.sources.count) points=\(general.charts.reduce(0) { $0 + $1.points.count })")
    }
}
