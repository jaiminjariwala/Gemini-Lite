import XCTest
@testable import GeminiLiteCore

final class WeatherSceneTests: XCTestCase {
    private func fixture(_ localDate: String = "2026-07-15T13:00:00", zone: String = "America/New_York", latitude: Double? = 41.8, code: Int = 0, wind: Double = 5) -> (WeatherSnapshot, Date) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        formatter.timeZone = TimeZone(identifier: zone)!
        let now = formatter.date(from: localDate)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = formatter.timeZone
        let start = calendar.startOfDay(for: now)
        let rise = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: start)!
        let set = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: start)!
        let day = WeatherDay(date: start, high: 23, low: 10, code: code, wind: wind, sunrise: rise, sunset: set)
        let current = WeatherCurrent(time: now, temperature: 20, feelsLike: 20, code: code, isDay: now >= rise && now < set, wind: wind)
        return (WeatherSnapshot(location: "Test location", timezone: zone, fetchedAt: now, preferredUnit: "celsius", latitude: latitude, selectedDay: 0, current: current, hours: [], days: [day]), now)
    }
    private func scene(_ snapshot: WeatherSnapshot, _ now: Date) -> WeatherScene {
        WeatherScene.select(snapshot: snapshot, day: snapshot.selected, now: now)
    }
    func testSeasonUsesLocalDateAndSouthernHemisphere() {
        let months = [1, 3, 6, 9]
        let north: [WeatherScene.Season] = [.winter, .spring, .summer, .autumn]
        let south: [WeatherScene.Season] = [.summer, .autumn, .winter, .spring]
        for (index, month) in months.enumerated() {
            let date = String(format: "2026-%02d-15T13:00:00", month)
            let (n, now) = fixture(date)
            let (s, then) = fixture(date, zone: "Australia/Sydney", latitude: -33.9)
            XCTAssertEqual(scene(n, now).season, north[index])
            XCTAssertEqual(scene(s, then).season, south[index])
        }
        // December in UTC is still November (spring) at this southern location.
        let (snapshot, now) = fixture("2026-11-30T23:30:00", zone: "America/Santiago", latitude: -33.4)
        XCTAssertEqual(scene(snapshot, now).season, .spring)
    }
    func testDaylightAndLocalTimeChooseScenes() {
        for (hour, period, resource) in [
            (8, WeatherScene.Period.morning, ["mild-sunny-boardwalk"]),
            (13, .afternoon, ["summer-shore-yoga", "summer-sandcastle"]),
            (19, .evening, ["summer-shore-yoga", "summer-sandcastle"]),
            (22, .night, ["mild-clear-night-pier", "night-meadow"])
        ] {
            let (snapshot, now) = fixture(String(format: "2026-07-15T%02d:00:00", hour))
            XCTAssertEqual(scene(snapshot, now).period, period)
            XCTAssertTrue(resource.contains(scene(snapshot, now).resource))
        }
        var (snapshot, now) = fixture("2026-12-15T17:00:00")
        snapshot.days[0].sunset = now.addingTimeInterval(-3600)
        XCTAssertEqual(scene(snapshot, now).period, .night) // Winter's earlier sunset.
        snapshot.days[0].sunset = nil; snapshot.days[0].sunrise = nil
        snapshot.current?.isDay = false
        XCTAssertEqual(scene(snapshot, now).period, .night)
    }
    func testWeatherOverridesSeasonAndWindDoesNotHidePrecipitation() {
        for (code, day, night) in [
            (53, ["rain-day-reading"], ["rain-night-lantern", "rain-night-ferry"]),
            (61, ["rain-day-house"], ["rain-night-lantern", "rain-night-ferry"]),
            (95, ["storm-day-shelter"], ["storm-night-porch"]),
            (75, ["snow-day-sled"], ["snow-night-garden"]),
            (48, ["fog-day-hillside"], ["fog-night-boat"]),
            (3, ["mild-cloudy-park"], ["mild-clear-night-pier", "night-meadow"])
        ] {
            for hour in [13, 22] {
                let (snapshot, now) = fixture(String(format: "2026-07-15T%02d:00:00", hour), code: code)
                XCTAssertTrue((hour == 13 ? day : night).contains(scene(snapshot, now).resource))
            }
        }
        let (rain, time) = fixture(code: 61, wind: 45)
        XCTAssertEqual(scene(rain, time).resource, "rain-day-house")
        let (camp, nightTime) = fixture("2026-07-15T22:00:00", wind: 30)
        XCTAssertEqual(scene(camp, nightTime).resource, "wind-night-tent")
        let (wind, windTime) = fixture(wind: 25)
        XCTAssertEqual(scene(wind, windTime).resource, "hillside-hiking")
    }

    func testDecemberMiamiUsesObservedConditionsInsteadOfSnow() {
        var (miami, morning) = fixture("2026-12-11T10:56:00", latitude: 25.76)
        miami.location = "Miami, Florida, United States"
        miami.current?.temperature = 19
        miami.preferredUnit = "fahrenheit"
        XCTAssertEqual(scene(miami, morning).resource, "mild-sunny-boardwalk")

        miami.current?.code = 3
        XCTAssertEqual(scene(miami, morning).resource, "mild-cloudy-park")
        miami.current?.code = 61
        XCTAssertEqual(scene(miami, morning).resource, "rain-day-house")
        miami.current?.code = 0
        miami.current?.temperature = -2
        XCTAssertEqual(scene(miami, morning).resource, "freezing-dry-day")
        miami.current?.code = 75
        XCTAssertEqual(scene(miami, morning).resource, "snow-day-sled")

        let (night, afterDark) = fixture("2026-12-11T22:00:00", latitude: 25.76)
        XCTAssertEqual(scene(night, afterDark).resource, "mild-clear-night-pier")
    }

    func testForecastDayDoesNotUseMidnightOrCurrentWeather() {
        var (snapshot, now) = fixture("2026-07-15T22:00:00", code: 61)
        let tomorrow = snapshot.calendar.date(byAdding: .day, value: 1, to: snapshot.selected.date)!
        snapshot.days[0].date = tomorrow
        snapshot.days[0].code = 0
        XCTAssertEqual(scene(snapshot, now).period, .afternoon)
        XCTAssertTrue(["summer-shore-yoga", "summer-sandcastle"].contains(scene(snapshot, now).resource))
    }
    func testOldSnapshotsDecodeWithoutLatitudeAndNewOnesPreserveIt() throws {
        let (snapshot, _) = fixture(latitude: -33.9)
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(WeatherSnapshot.self, from: data).latitude, -33.9)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "latitude")
        let old = try JSONDecoder().decode(WeatherSnapshot.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.latitude)
    }
    func testAssetCatalogIsCompleteAndContainsNoVideos() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let assets = root.appendingPathComponent("Sources/GeminiLite/Resources/Weather")
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: assets.appendingPathComponent("Scenes/sources.json"))) as? [[String: Any]])
        XCTAssertEqual(Set(manifest.compactMap { $0["asset"] as? String }), Set(WeatherScene.resources.map { $0 + ".jpg" }))
        let originals = manifest.filter { $0["kind"] as? String == "original" }
        XCTAssertEqual(originals.compactMap { $0["asset"] as? String }, ["hillside-hiking.jpg"])
        let scenes = try FileManager.default.contentsOfDirectory(atPath: assets.appendingPathComponent("Scenes").path)
        XCTAssertEqual(Set(scenes.filter { $0.hasSuffix(".jpg") }), Set(WeatherScene.resources.map { $0 + ".jpg" }))
        for entry in manifest {
            if entry["kind"] as? String == "original" {
                XCTAssertTrue((entry["source"] as? String)?.hasPrefix("https://oddfellows.tv/wp-content/uploads/") == true)
            } else {
                XCTAssertEqual(entry["kind"] as? String, "reference-generated")
                XCTAssertNotNil(entry["prompt"])
            }
            let asset = assets.appendingPathComponent("Scenes").appendingPathComponent(try XCTUnwrap(entry["asset"] as? String))
            XCTAssertGreaterThan(try Data(contentsOf: asset).count, 1000)
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: assets.path)
        XCTAssertFalse(files.contains { ["mp4", "mov", "webm", "gif"].contains(URL(fileURLWithPath: $0).pathExtension) })
        for code in [-1, 0, 1, 2, 3, 45, 48, 51, 55, 61, 65, 71, 77, 80, 85, 95, 99] {
            for month in [1, 4, 7, 10] {
                for hour in [8, 13, 19, 22] {
                    let (snapshot, now) = fixture(String(format: "2026-%02d-15T%02d:00:00", month, hour), code: code)
                    XCTAssertTrue(WeatherScene.resources.contains(scene(snapshot, now).resource))
                }
            }
        }
    }
    func testEveryClearSeasonAndTimeAvoidsCafeDefaults() {
        var choices = Set<String>()
        for month in [1, 4, 7, 10] {
            for hour in [8, 13, 19, 22] {
                let (snapshot, now) = fixture(String(format: "2026-%02d-15T%02d:00:00", month, hour))
                let selected = scene(snapshot, now)
                XCTAssertFalse(selected.resource.contains("cafe"))
                XCTAssertEqual(scene(snapshot, now), selected) // No redraw/relaunch shuffle.
                choices.insert(selected.resource)
            }
        }
        XCTAssertGreaterThanOrEqual(choices.count, 6)
    }
    func testDailyRotationIncludesMultipleAppropriateNightAndRainActivities() {
        var clear = Set<String>(), rain = Set<String>()
        for day in 1...12 {
            let date = String(format: "2026-07-%02dT22:00:00", day)
            let (s, now) = fixture(date)
            let (r, _) = fixture(date, code: 61)
            clear.insert(scene(s, now).resource)
            rain.insert(scene(r, now).resource)
        }
        XCTAssertEqual(clear, Set(["mild-clear-night-pier", "night-meadow"]))
        XCTAssertEqual(rain, Set(["rain-night-lantern", "rain-night-ferry"]))
    }

}
