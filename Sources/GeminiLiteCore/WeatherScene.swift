import Foundation

/// Selects hillside hiking and generated scenes. Weather takes priority over
/// seasonal activity; date and daylight are evaluated in the forecast's timezone.
public struct WeatherScene: Equatable, Sendable {
    public enum Season: String, CaseIterable, Sendable { case spring, summer, autumn, winter }
    public enum Period: String, CaseIterable, Sendable { case morning, afternoon, evening, night }
    public let resource: String
    public let season: Season
    public let period: Period
    public var isDark: Bool { period == .night || resource.contains("night") }
    /// Horizontal subject location in the original artwork, used when a
    /// panoramic scene needs to crop into the weather banner.
    public var subjectX: Double {
        switch resource {
        case "rain-night-ferry": return 0.72
        case "snow-day-sled", "rain-day-house": return 0.33
        case "storm-night-porch": return 0.25
        case "storm-day-shelter": return 0.28
        case "wind-night-tent": return 0.74
        case "rain-day-reading": return 0.66
        case "rain-night-lantern", "fog-night-boat": return 0.64
        case "night-meadow": return 0.78
        case "hillside-hiking", "autumn-hiking", "fog-day-hillside": return 0.23
        case "freezing-fog-day": return 0.23
        case "freezing-fog-night": return 0.75
        case "freezing-dry-night", "spring-pond-painting", "autumn-lane-cycling": return 0.66
        case "freezing-dry-day": return 0.62
        case "spring-gardening": return 0.43
        case "mild-sunny-boardwalk", "mild-cloudy-park", "mild-clear-night-pier", "cold-dry-kite": return 0.40
        default: return 0.50
        }
    }
    public static let resources = [
        "autumn-hiking", "autumn-lane-cycling", "cold-dry-kite",
        "fog-day-hillside", "fog-night-boat", "freezing-dry-day",
        "freezing-dry-night", "freezing-fog-day", "freezing-fog-night",
        "hillside-hiking", "mild-clear-night-pier", "mild-cloudy-park",
        "mild-sunny-boardwalk", "night-meadow", "rain-day-house",
        "rain-day-reading", "rain-night-ferry", "rain-night-lantern",
        "snow-day-sled", "snow-night-garden", "spring-gardening",
        "spring-pond-painting", "storm-day-shelter", "storm-night-porch",
        "summer-sandcastle", "summer-shore-yoga", "wind-night-tent"
    ]

    public static func season(on date: Date, calendar: Calendar, latitude: Double?) -> Season {
        // Older saved snapshots have no coordinates: retain a northern-calendar
        // fallback instead of guessing hemisphere from a city name or UTC offset.
        let month = calendar.component(.month, from: date)
        let localMonth = latitude.map { $0 < 0 ? (month + 5) % 12 + 1 : month } ?? month
        switch localMonth {
        case 3...5: return .spring
        case 6...8: return .summer
        case 9...11: return .autumn
        default: return .winter
        }
    }

    public static func select(snapshot: WeatherSnapshot, day: WeatherDay, now: Date = Date()) -> Self {
        let calendar = snapshot.calendar
        let today = calendar.isDate(day.date, inSameDayAs: now)
        // A daily forecast represents daytime, never its midnight timestamp.
        let time = today ? now : calendar.date(bySettingHour: 13, minute: 0, second: 0, of: day.date) ?? day.date
        let hour = calendar.component(.hour, from: time)
        let period: Period
        if !today { period = .afternoon }
        else if let sunrise = day.sunrise, let sunset = day.sunset {
            if time < sunrise || time >= sunset { period = .night }
            else if time >= sunset.addingTimeInterval(-90 * 60) { period = .evening }
            else { period = hour < 11 ? .morning : .afternoon }
        } else if let current = snapshot.current, abs(current.time.timeIntervalSince(now)) < 3600, !current.isDay {
            period = .night
        } else {
            switch hour {
            case 6..<11: period = .morning
            case 11..<17: period = .afternoon
            case 17..<19: period = .evening
            default: period = .night
            }
        }
        let season = season(on: day.date, calendar: calendar, latitude: snapshot.latitude)
        let current = today ? snapshot.current : nil
        let code = current?.code ?? day.code
        let night = period == .night
        // The calendar suggests an activity. Only a snow condition can choose snowy artwork.
        // Temperatures are stored in Celsius regardless of the card's display unit.
        let temperature = current?.temperature ?? day.high
        let freezing = temperature <= 0
        let mild = temperature >= 15
        let tropical = snapshot.latitude.map { abs($0) <= 23.44 } ?? false
        // A stable daily/location choice adds variety without changing the
        // illustration every time SwiftUI redraws or the app is relaunched.
        let dayNumber = calendar.ordinality(of: .day, in: .era, for: day.date) ?? 0
        let seed = snapshot.location.utf8.reduce(dayNumber) { ($0 + Int($1)) % 1_000_003 }
        func pick(_ candidates: [String]) -> String { candidates[seed % candidates.count] }
        let resource: String
        switch code {
        case 71...77, 85, 86:
            resource = night ? "snow-night-garden" : "snow-day-sled"
        case 95...99:
            resource = night ? "storm-night-porch" : "storm-day-shelter"
        case 51...57, 61...67, 80...82:
            if night { resource = pick(["rain-night-lantern", "rain-night-ferry"]) }
            else { resource = !freezing && (51...55).contains(code) ? "rain-day-reading" : "rain-day-house" }
        case 45, 48:
            if freezing { resource = night ? "freezing-fog-night" : "freezing-fog-day" }
            else { resource = night ? "fog-night-boat" : "fog-day-hillside" }
        default:
            if freezing {
                resource = night ? "freezing-dry-night" : "freezing-dry-day"
            } else if (current?.wind ?? day.wind ?? 0) >= 25 {
                if night { resource = "wind-night-tent" }
                else if season == .winter { resource = "cold-dry-kite" }
                else { resource = season == .autumn ? "autumn-hiking" : "hillside-hiking" }
            } else if night {
                let warmSeason = season == .spring || season == .summer || (tropical && mild)
                resource = warmSeason ? pick(["mild-clear-night-pier", "night-meadow"]) : "mild-clear-night-pier"
            } else if code == 3 {
                resource = mild ? "mild-cloudy-park" : season == .winter ? "cold-dry-kite" : "fog-day-hillside"
            } else if !(0...3).contains(code) {
                resource = season == .winter && !mild ? "cold-dry-kite" : "hillside-hiking"
            } else if tropical && mild {
                resource = temperature >= 24 ? pick(["summer-shore-yoga", "summer-sandcastle", "mild-sunny-boardwalk"]) : "mild-sunny-boardwalk"
            } else {
                switch season {
                case .spring:
                    resource = period == .morning ? "spring-gardening" : pick(["spring-gardening", "hillside-hiking", "spring-pond-painting"])
                case .summer:
                    if !mild { resource = "hillside-hiking" }
                    else if period == .morning {
                        resource = temperature >= 24 ? "summer-shore-yoga" : "mild-sunny-boardwalk"
                    } else { resource = pick(["summer-sandcastle", "summer-shore-yoga"]) }
                case .autumn:
                    resource = temperature >= 8 ? pick(["autumn-hiking", "autumn-lane-cycling"]) : "autumn-hiking"
                case .winter: resource = mild ? "mild-sunny-boardwalk" : "cold-dry-kite"
                }
            }
        }
        return .init(resource: resource, season: season, period: period)
    }
}
