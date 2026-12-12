import AppKit
import SwiftUI
import XCTest
@testable import GeminiLite
@testable import GeminiLiteCore

final class WeatherSceneRenderingTests: XCTestCase {
    @MainActor func testWeatherCardsRenderOriginalDayNightAndSnowImages() throws {
        let formatter = ISO8601DateFormatter()
        for (name, timestamp, code) in [
            ("clear-night", "2026-07-16T22:00:00Z", 0),
            ("summer-day", "2026-07-15T13:00:00Z", 0),
            ("rain-night", "2026-07-15T22:00:00Z", 61),
            ("snow-day", "2026-12-15T13:00:00Z", 75),
            ("spring-morning", "2026-04-15T08:00:00Z", 0),
            ("autumn-afternoon", "2026-10-15T13:00:00Z", 0),
            ("fog-day", "2026-07-15T13:00:00Z", 48),
            ("drizzle-day", "2026-07-15T13:00:00Z", 53),
            ("rain-day", "2026-07-15T13:00:00Z", 61),
            ("wind-night", "2026-07-15T22:00:00Z", 3),
            ("storm-day", "2026-07-15T13:00:00Z", 95),
            ("storm-night", "2026-07-15T22:00:00Z", 95),
            ("snow-night", "2026-12-15T22:00:00Z", 75),
            ("miami-clear", "2026-12-11T15:56:00Z", 0),
            ("miami-cloudy", "2026-12-11T18:00:00Z", 3),
            ("miami-night", "2026-12-12T03:00:00Z", 0),
            ("cold-dry", "2026-12-11T13:00:00Z", 0)
        ] {
            let now = try XCTUnwrap(formatter.date(from: timestamp))
            let miami = name.hasPrefix("miami")
            let cold = name == "cold-dry"
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = miami ? try XCTUnwrap(TimeZone(identifier: "America/New_York")) : .gmt
            let start = calendar.startOfDay(for: now)
            let day = WeatherDay(date: start, high: cold ? 2 : miami ? 21 : 23, low: cold ? -6 : miami ? 11 : 10,
                                 code: code, sunrise: start.addingTimeInterval(6 * 3600), sunset: start.addingTimeInterval(20 * 3600))
            let current = WeatherCurrent(time: now, temperature: cold ? -2 : 19, feelsLike: cold ? -4 : 17,
                                         code: code, isDay: !name.contains("night"), wind: name == "wind-night" ? 35 : nil)
            let hours = (1...8).map { offset in
                WeatherHour(time: now.addingTimeInterval(Double(offset) * 3600), temperature: current.temperature,
                            code: code, precipitationProbability: 0)
            }
            let snapshot = WeatherSnapshot(location: miami ? "Miami, Florida" : "Providence, Rhode Island",
                                           timezone: calendar.timeZone.identifier, fetchedAt: now, preferredUnit: "celsius",
                                           latitude: miami ? 25.76 : 41.8, selectedDay: 0, current: current, hours: hours, days: [day])
            try verifyCard(snapshot, now: now, named: name, width: 520)
        }
    }

    @MainActor func testWeatherBannersAcrossCountriesAndSeasons() throws {
        let cases: [(name: String, location: String, timezone: String, latitude: Double, date: String,
                     temperature: Double, code: Int, season: WeatherScene.Season, artwork: [String])] = [
            ("nuuk-freezing-fog", "Nuuk, Greenland", "America/Nuuk", 64.18, "2026-12-11 13:45", -2, 45, .winter, ["freezing-fog-day"]),
            ("nuuk-freezing-fog-night", "Nuuk, Greenland", "America/Nuuk", 64.18, "2026-12-11 18:00", -3, 48, .winter, ["freezing-fog-night"]),
            ("helsinki-spring-freeze", "Helsinki, Finland", "Europe/Helsinki", 60.17, "2026-03-15 13:00", -3, 0, .spring, ["freezing-dry-day"]),
            ("helsinki-clear-freezing-night", "Helsinki, Finland", "Europe/Helsinki", 60.17, "2026-03-15 22:00", -5, 0, .spring, ["freezing-dry-night"]),
            ("kyoto-spring", "Kyoto, Japan", "Asia/Tokyo", 35.01, "2026-04-18 09:00", 18, 0, .spring, ["spring-gardening"]),
            ("kyoto-spring-painting", "Kyoto, Japan", "Asia/Tokyo", 35.01, "2026-04-20 14:00", 18, 0, .spring, ["spring-pond-painting"]),
            ("montreal-autumn", "Montreal, Canada", "America/Toronto", 45.50, "2026-10-15 13:00", 10, 1, .autumn, ["autumn-hiking", "autumn-lane-cycling"]),
            ("berlin-autumn-cycling", "Berlin, Germany", "Europe/Berlin", 52.52, "2026-10-16 13:00", 13, 0, .autumn, ["autumn-lane-cycling"]),
            ("sydney-morning", "Sydney, New South Wales, Australia", "Australia/Sydney", -33.87, "2026-12-12 07:29", 22, 2, .summer, ["mild-sunny-boardwalk"]),
            ("surat-night", "Surat, Gujarat, India", "Asia/Kolkata", 21.17, "2026-12-12 01:54", 21, 0, .winter, ["mild-clear-night-pier", "night-meadow"]),
            ("sydney-summer", "Sydney, Australia", "Australia/Sydney", -33.87, "2026-12-15 13:00", 28, 0, .summer, ["summer-shore-yoga", "summer-sandcastle"]),
            ("sydney-summer-yoga", "Sydney, Australia", "Australia/Sydney", -33.87, "2026-12-16 09:00", 28, 0, .summer, ["summer-shore-yoga"]),
            ("reykjavik-cool-summer", "Reykjavík, Iceland", "Atlantic/Reykjavik", 64.15, "2026-07-15 13:00", 12, 0, .summer, ["hillside-hiking"]),
            ("santiago-winter", "Santiago, Chile", "America/Santiago", -33.45, "2026-07-18 13:00", 9, 0, .winter, ["cold-dry-kite"]),
            ("cape-town-spring-clouds", "Cape Town, South Africa", "Africa/Johannesburg", -33.92, "2026-09-15 13:00", 18, 3, .spring, ["mild-cloudy-park"]),
            ("singapore-warm-january", "Singapore", "Asia/Singapore", 1.35, "2026-01-15 13:00", 30, 0, .winter, ["summer-shore-yoga", "summer-sandcastle", "mild-sunny-boardwalk"]),
            ("singapore-rain", "Singapore", "Asia/Singapore", 1.35, "2026-01-15 13:00", 28, 61, .winter, ["rain-day-house"]),
            ("montreal-active-snow", "Montreal, Canada", "America/Toronto", 45.50, "2026-12-11 13:00", -6, 75, .winter, ["snow-day-sled"])
        ]
        for item in cases {
            let zone = try XCTUnwrap(TimeZone(identifier: item.timezone))
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = zone
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            let now = try XCTUnwrap(formatter.date(from: item.date))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let start = calendar.startOfDay(for: now)
            let arctic = item.location.hasPrefix("Nuuk")
            let day = WeatherDay(date: start, high: item.temperature + 2, low: item.temperature - 3,
                                 code: item.code, sunrise: start.addingTimeInterval((arctic ? 10.5 : 6) * 3600),
                                 sunset: start.addingTimeInterval((arctic ? 14.75 : 18) * 3600))
            let current = WeatherCurrent(time: now, temperature: item.temperature, feelsLike: item.temperature - 2,
                                         code: item.code, isDay: !item.name.hasSuffix("night"))
            let snapshot = WeatherSnapshot(location: item.location, timezone: item.timezone, fetchedAt: now,
                                           preferredUnit: "celsius", latitude: item.latitude, selectedDay: 0,
                                           current: current, hours: [], days: [day])
            let scene = WeatherScene.select(snapshot: snapshot, day: day, now: now)
            XCTAssertEqual(scene.season, item.season, item.name)
            XCTAssertTrue(item.artwork.contains(scene.resource), "\(item.name): \(scene.resource)")
            try verifyCard(snapshot, now: now, named: item.name, width: 520)
            try verifyCard(snapshot, now: now, named: item.name, width: 320)
        }
    }

    @MainActor private func verifyCard(_ snapshot: WeatherSnapshot, now: Date, named name: String, width: Int) throws {
        let renderer = ImageRenderer(content: WeatherCardContent(snapshot: snapshot, now: now).frame(width: CGFloat(width)))
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, width)
        XCTAssertGreaterThan(image.height, 340)
        if let folder = ProcessInfo.processInfo.environment["GEMINI_WEATHER_PREVIEW_DIR"] {
            let bitmap = NSBitmapImageRep(cgImage: image)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            let filename = width == 520 ? name : name + "-" + String(width)
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(filename + ".png"))
        }
    }
}
