import XCTest
import Foundation
import GeminiLiteCore
@testable import GeminiLite

@MainActor final class LiveWeatherTests: XCTestCase {
    private func snapshot(at date: Date, code: Int = 0, offset: Int = 0) throws -> WeatherSnapshot {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
        let start = calendar.startOfDay(for: date)
        let days = (0..<3).map { n in ["time": start.addingTimeInterval(Double(n) * 86400).timeIntervalSince1970, "high": 15.0, "low": 6.0] }
        let daily: [String: Any] = ["time": days.map { $0["time"]! }, "temperature_2m_max": [15, 15, 15], "temperature_2m_min": [6, 6, 6], "weather_code": [code, code, code], "precipitation_probability_max": [0, 0, 0], "wind_speed_10m_max": [5, 5, 5], "uv_index_max": [1, 1, 1], "sunrise": days.map { $0["time"]! + 21600 }, "sunset": days.map { $0["time"]! + 64800 }]
        let payload: [String: Any] = ["timezone": "GMT", "current": ["time": date.timeIntervalSince1970, "temperature_2m": 12, "apparent_temperature": 11, "weather_code": code, "is_day": 1], "hourly": ["time": [date.timeIntervalSince1970], "temperature_2m": [12], "weather_code": [code], "precipitation_probability": [0]], "daily": daily]
        // Internal decoder is exercised in the Core tests; public fetching here uses the stub.
        let decoder = JSONDecoder()
        let encoded = """
        {"location":"Paris","timezone":"GMT","fetchedAt":\(date.timeIntervalSinceReferenceDate),"preferredUnit":"celsius","latitude":48.8,"longitude":2.3,"liveToday":\(offset == 0),"selectedDay":\(offset),"current":{"time":\(date.timeIntervalSinceReferenceDate),"temperature":12,"feelsLike":11,"code":\(code),"isDay":true},"hours":[],"days":[\((0..<3).map { n in "{\"date\":\(start.addingTimeInterval(Double(n)*86400).timeIntervalSinceReferenceDate),\"high\":15,\"low\":6,\"code\":\(code)}" }.joined(separator: ","))]}
        """
        _ = payload
        return try decoder.decode(WeatherSnapshot.self, from: Data(encoded.utf8))
    }
    func testMidnightRollsTodayButKeepsExplicitForecastDate() throws {
        let before = ISO8601DateFormatter().date(from: "2026-12-10T23:50:00Z")!, after = before.addingTimeInterval(1200)
        let today = try snapshot(at: before), fixed = try snapshot(at: before, offset: 1), fresh = try snapshot(at: after, code: 61)
        let rolled = today.replacing(with: fresh, now: after)
        XCTAssertTrue(rolled.calendar.isDate(rolled.selected.date, inSameDayAs: after)); XCTAssertEqual(rolled.current?.code, 61)
        XCTAssertEqual(fixed.replacing(with: fresh, now: after).selected.date, fixed.selected.date)
        XCTAssertFalse(fixed.canRefresh(now: after.addingTimeInterval(86400)))
        XCTAssertFalse(WeatherRefreshPolicy.shouldAttempt(lastAttempt: after, now: after.addingTimeInterval(60)))
    }
    func testRainChangesTheFrogScene() throws {
        let date = ISO8601DateFormatter().date(from: "2026-06-10T12:00:00Z")!
        let sunny = try snapshot(at: date), rain = try snapshot(at: date, code: 61)
        let before = WeatherScene.select(snapshot: sunny, day: sunny.selected, now: date)
        let after = WeatherScene.select(snapshot: rain, day: rain.selected, now: date)
        XCTAssertNotEqual(before.resource, after.resource); XCTAssertTrue(after.resource.hasPrefix("rain-"))
    }
    func testInactiveChatUpdatesAndFetchesSharedLocationOnce() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [LiveWeatherProtocol.self]
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("workspace.json")
        let store = WorkspaceStore(saveURL: path, restoreCredentials: false, weatherSession: URLSession(configuration: config), startLiveUpdates: false)
        let stale = try snapshot(at: Date().addingTimeInterval(-1800))
        var a = ChatTurn(role: "assistant", text: "Old sunny weather"); a.weather = stale
        var b = ChatTurn(role: "assistant", text: "Old sunny weather"); b.weather = stale
        let active = Conversation(title: "Active", turns: [a]), inactive = Conversation(title: "Other", turns: [b])
        store.conversations = [active, inactive]; store.activeID = active.id; store.turns = active.turns
        await store.refreshSavedWeather()
        XCTAssertEqual(store.turns[0].weather?.current?.code, 61)
        XCTAssertEqual(store.conversations[1].turns[0].weather?.current?.code, 61)
        XCTAssertTrue(store.turns[0].text.lowercased().contains("rain"))
        XCTAssertTrue(store.weatherRefreshing.isEmpty)
        XCTAssertNil(store.error)
        let updated = try XCTUnwrap(store.turns[0].weather?.fetchedAt)
        await store.refreshSavedWeather(now: updated.addingTimeInterval(60))
        XCTAssertEqual(store.turns[0].weather?.fetchedAt, updated)
        let restored = WorkspaceStore(saveURL: path, restoreCredentials: false, startLiveUpdates: false)
        XCTAssertEqual(restored.conversations[1].turns[0].weather?.current?.code, 61)
    }

}

private final class LiveWeatherProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let now = Date(), start = Calendar(identifier: .gregorian).startOfDay(for: Date())
        let timestamps = [start.timeIntervalSince1970, start.addingTimeInterval(86400).timeIntervalSince1970]
        let data: [String: Any] = ["timezone":"GMT", "current":["time":now.timeIntervalSince1970,"temperature_2m":10,"apparent_temperature":8,"weather_code":61,"is_day":1], "hourly":["time":[now.timeIntervalSince1970],"temperature_2m":[10],"weather_code":[61],"precipitation_probability":[90]], "daily":["time":timestamps,"temperature_2m_max":[14,14],"temperature_2m_min":[6,6],"weather_code":[61,61],"precipitation_probability_max":[90,90],"wind_speed_10m_max":[10,10],"uv_index_max":[1,1],"sunrise":timestamps.map { $0 + 21600 },"sunset":timestamps.map { $0 + 64800 }]]
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: data)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
