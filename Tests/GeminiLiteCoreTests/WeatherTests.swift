import XCTest
@testable import GeminiLiteCore

final class WeatherTests: XCTestCase {
    static let weatherZone = TimeZone(identifier: "America/New_York")!
    static func fixture(now: Date, missingTemperature: Bool = false) throws -> Data {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = weatherZone
        let today = calendar.startOfDay(for: now), tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let times = [today.timeIntervalSince1970, tomorrow.timeIntervalSince1970]
        let current: [String: Any] = ["time": now.timeIntervalSince1970, "temperature_2m": 10, "apparent_temperature": 8, "weather_code": 2, "is_day": 1, "relative_humidity_2m": 60, "wind_speed_10m": 12]
        let hourly: [String: Any] = ["time": [now.timeIntervalSince1970, now.addingTimeInterval(3600).timeIntervalSince1970], "temperature_2m": [10, NSNull()], "weather_code": [2, 3], "precipitation_probability": [20, NSNull()]]
        let highs: [Any] = missingTemperature ? [NSNull(), 17] : [14, 17]
        let rises = times.map { $0 + 25200.0 }, sets = times.map { $0 + 61200.0 }
        let daily: [String: Any] = ["time": times, "temperature_2m_max": highs, "temperature_2m_min": [4, 5], "weather_code": [2, 61], "precipitation_probability_max": [20, 70], "wind_speed_10m_max": [18, 25], "uv_index_max": [2.1, 1.2], "sunrise": rises, "sunset": sets]
        return try JSONSerialization.data(withJSONObject: ["timezone": "America/New_York", "current": current, "hourly": hourly, "daily": daily])
    }
    func testLocationTimezoneAndRequestedDay() throws {
        // UTC has crossed midnight while New York is still on the previous day.
        let now = ISO8601DateFormatter().date(from: "2026-12-07T02:00:00Z")!
        let place = WeatherClient.Place(name: "Providence", admin1: "Rhode Island", country: "United States", latitude: 41.8, longitude: -71.4)
        let today = try WeatherClient.decode(Self.fixture(now: now), place: place, input: .init(location: "Providence", unit: "fahrenheit"), now: now)
        XCTAssertEqual(today.latitude, 41.8)
        XCTAssertEqual(today.selectedDay, 0); XCTAssertTrue(today.isToday(today.selected, now: now))
        XCTAssertLessThan(try today.modelFacts().utf8.count, 16_000)
        XCTAssertEqual(today.hours.count, 1) // Null hourly values are skipped, never displayed as zero.
        XCTAssertEqual(today.temperature(0, fahrenheit: true), "32°")
        XCTAssertEqual(today.temperature(-10, fahrenheit: true), "14°")
        let tomorrow = try WeatherClient.decode(Self.fixture(now: now), place: place, input: .init(location: "Providence", dayOffset: 1), now: now)
        XCTAssertEqual(tomorrow.selectedDay, 1); XCTAssertEqual(tomorrow.selected.high, 17)
        XCTAssertEqual(try JSONDecoder().decode(WeatherSnapshot.self, from: JSONEncoder().encode(today)), today)
        XCTAssertThrowsError(try WeatherClient.decode(Self.fixture(now: now, missingTemperature: true), place: place, input: .init(location: "Providence"), now: now))
    }
    func testIntentValidationAndOldChatCompatibility() throws {
        let reply = try ModelReply.decode(#"{"text":"Checking weather","diagram":null,"weatherRequest":{"location":"Providence, RI","dayOffset":1,"unit":"fahrenheit"}}"#)
        XCTAssertEqual(reply.weatherRequest?.dayOffset, 1)
        XCTAssertThrowsError(try WeatherRequest(location: "", dayOffset: 0).validated())
        XCTAssertThrowsError(try WeatherRequest(location: "Paris", dayOffset: 30).validated())
        let old = try JSONDecoder().decode(ChatTurn.self, from: Data(#"{"id":"00000000-0000-0000-0000-000000000001","role":"assistant","text":"Hello"}"#.utf8))
        XCTAssertNil(old.weather)
        XCTAssertEqual(WeatherCondition(code: 95, isDay: false).scene, "rain")
        XCTAssertEqual(WeatherCondition(code: 71, isDay: false).scene, "snow")
        XCTAssertEqual(WeatherCondition(code: 0, isDay: false).scene, "night")
    }
    func testRequestedPresentation() {
        for question in ["What's the weather?", "What's the weather today?", "Weather in Paris tomorrow"] {
            XCTAssertEqual(WeatherPresentation.requested(for: question), .today)
        }
        for question in ["What's the weather this week?", "Show me full weather", "Hourly forecast", "10-day weather", "Weather for the next 5 days"] {
            XCTAssertEqual(WeatherPresentation.requested(for: question), .full)
        }
    }
    func testOriginalIconMappingsPreserveDayNightAndSeverity() {
        XCTAssertEqual(WeatherCondition(code: 0, isDay: true).iconName, "clear_day")
        XCTAssertEqual(WeatherCondition(code: 0, isDay: false).iconName, "clear_night")
        XCTAssertEqual(WeatherCondition(code: 2, isDay: false).iconName, "partly_cloudy_night")
        XCTAssertEqual(WeatherCondition(code: 65, isDay: true).iconName, "heavy_rain")
        XCTAssertEqual(WeatherCondition(code: 75, isDay: true).iconName, "heavy_snow")
        XCTAssertEqual(WeatherCondition(code: 99, isDay: false).iconName, "strong_tstorms")
        XCTAssertEqual(WeatherCondition(code: -1, isDay: true).iconName, "not_available")
    }
    func testWeatherSummaryUsesGroundedSystemInstructions() throws {
        let request = try CloudClient.request(connection: .init(), token: "test", turns: [.init(role: "user", text: "VERIFIED SNAPSHOT")], context: "", diagram: .init(), weatherContext: true)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertTrue((messages[0]["content"] as? String)?.contains("Do not fetch or request weather again") == true)
    }
    func testLiveToolTransportAndUnknownLocation() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [WeatherStub.self]
        let session = URLSession(configuration: config)
        let forecast = try await WeatherClient.fetch(.init(location: "Providence, RI", unit: "fahrenheit"), session: session)
        XCTAssertEqual(forecast.location, "Providence, Rhode Island, United States")
        XCTAssertEqual(forecast.preferredUnit, "fahrenheit")
        do { _ = try await WeatherClient.fetch(.init(location: "Missing City"), session: session); XCTFail("Missing location must not silently use another city") }
        catch { XCTAssertTrue(error.localizedDescription.contains("couldn't find")) }
    }
}
private final class WeatherStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let url = request.url!, data: Data
            if url.host == "geocoding-api.open-meteo.com" {
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "name" }?.value
                data = Data((query == "Missing City" ? #"{"results":[]}"# : #"{"results":[{"name":"Providence","admin1":"Rhode Island","country":"United States","latitude":41.8,"longitude":-71.4}]}"#).utf8)
            } else {
                data = try WeatherTests.fixture(now: Date())
            }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
