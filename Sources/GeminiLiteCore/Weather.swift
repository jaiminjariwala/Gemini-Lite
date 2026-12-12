import Foundation

public enum WeatherPresentation: String, Codable, Sendable {
    case today, full
    public static func requested(for question: String) -> Self {
        let text = question.lowercased().replacingOccurrences(of: "-", with: " ")
        let detailed = #"\b(week|weekly|weekend|full|detailed|detail|extended|hourly|next\s+\d+\s+days?|\d+\s+day|all\s+(the\s+)?weather)\b"#
        return text.range(of: detailed, options: .regularExpression) == nil ? .today : .full
    }
}

public struct WeatherRequest: Codable, Equatable, Sendable {
    public var location: String
    public var dayOffset: Int
    public var unit: String
    public init(location: String, dayOffset: Int = 0, unit: String = "celsius") { self.location = location; self.dayOffset = dayOffset; self.unit = unit }
    public func validated() throws -> Self {
        guard (2...120).contains(location.trimmingCharacters(in: .whitespacesAndNewlines).count), (-7...15).contains(dayOffset), ["celsius", "fahrenheit"].contains(unit) else { throw WeatherError.unsupported }
        return self
    }
}
public struct WeatherCurrent: Codable, Equatable, Sendable {
    public var time: Date; public var temperature: Double; public var feelsLike: Double; public var code: Int; public var isDay: Bool
    public var humidity: Double?; public var wind: Double?
}
public struct WeatherHour: Codable, Equatable, Identifiable, Sendable {
    public var time: Date; public var temperature: Double; public var code: Int; public var precipitationProbability: Double?
    public var id: Date { time }
}
public struct WeatherDay: Codable, Equatable, Identifiable, Sendable {
    public var date: Date; public var high: Double; public var low: Double; public var code: Int
    public var precipitationProbability: Double?; public var wind: Double?; public var uv: Double?; public var sunrise: Date?; public var sunset: Date?
    public var id: Date { date }
}
public struct WeatherSnapshot: Codable, Equatable, Sendable {
    public var location: String; public var timezone: String; public var fetchedAt: Date; public var preferredUnit: String
    public var presentation: WeatherPresentation? = nil
    public var latitude: Double? = nil
    public var longitude: Double? = nil
    public var liveToday: Bool? = nil
    public var selectedDay: Int; public var current: WeatherCurrent?; public var hours: [WeatherHour]; public var days: [WeatherDay]
    public var selected: WeatherDay { days[min(max(0, selectedDay), days.count - 1)] }
    public var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: timezone) ?? .gmt; return c }
    public func isToday(_ day: WeatherDay, now: Date = Date()) -> Bool { calendar.isDate(day.date, inSameDayAs: now) }
    public func temperature(_ celsius: Double, fahrenheit: Bool) -> String { String(Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded())) + "°" }
    public func fallbackAnswer() -> String {
        let unit = preferredUnit == "fahrenheit", day = selected
        let live = isToday(day) ? current : nil
        let condition = WeatherCondition(code: live?.code ?? day.code, isDay: live?.isDay ?? true).title.lowercased()
        let formatter = DateFormatter(); formatter.timeZone = calendar.timeZone; formatter.dateFormat = "EEEE"
        let when = isToday(day) ? "Today" : formatter.string(from: day.date)
        let currentText = live.map { "\(temperature($0.temperature, fahrenheit: unit))\(unit ? "F" : "C"), " } ?? ""
        return "\(when) in \(location): \(currentText)\(condition), with a high of \(temperature(day.high, fahrenheit: unit))\(unit ? "F" : "C") and a low of \(temperature(day.low, fahrenheit: unit))\(unit ? "F" : "C")."
    }
    public func modelFacts() throws -> String {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        var compact = self
        let start = isToday(selected) ? (current?.time ?? fetchedAt) : selected.date
        compact.hours = Array(hours.filter { $0.time >= start }.prefix(24))
        return String(decoding: try encoder.encode(compact), as: UTF8.self)
    }
}
public struct WeatherCondition: Sendable {
    public let title: String; public let symbol: String; public let scene: String
    public let iconName: String
    public init(code: Int, isDay: Bool) {
        switch code {
        case 0: iconName = isDay ? "clear_day" : "clear_night"
        case 1: iconName = isDay ? "clear_day" : "mostly_clear_night"
        case 2: iconName = isDay ? "partly_cloudy_day" : "partly_cloudy_night"
        case 3: iconName = "cloudy"
        case 45, 48: iconName = "haze_fog_dust_smoke"
        case 51...57: iconName = "drizzle"
        case 61, 63, 81: iconName = "showers_rain"
        case 65, 66, 67, 82: iconName = "heavy_rain"
        case 80: iconName = isDay ? "scattered_showers_day" : "scattered_showers_night"
        case 71, 73, 85: iconName = "snow_showers_snow"
        case 75, 86: iconName = "heavy_snow"
        case 77: iconName = "flurries"
        case 95: iconName = "isolated_tstorms"
        case 96...99: iconName = "strong_tstorms"
        default: iconName = "not_available"
        }
        switch code {
        case 0, 1: title = code == 0 ? "Clear" : "Mostly clear"; symbol = isDay ? "sun.max.fill" : "moon.stars.fill"; scene = isDay ? "sunny" : "night"
        case 2: title = "Partly cloudy"; symbol = isDay ? "cloud.sun.fill" : "cloud.moon.fill"; scene = isDay ? "cloudy" : "night"
        case 3: title = "Cloudy"; symbol = "cloud.fill"; scene = isDay ? "cloudy" : "night"
        case 45, 48: title = "Foggy"; symbol = "cloud.fog.fill"; scene = "cloudy"
        case 51...57: title = "Drizzle"; symbol = "cloud.drizzle.fill"; scene = "rain"
        case 61...67, 80...82: title = "Rain"; symbol = "cloud.rain.fill"; scene = "rain"
        case 71...77, 85, 86: title = "Snow"; symbol = "cloud.snow.fill"; scene = "snow"
        case 95...99: title = "Thunderstorms"; symbol = "cloud.bolt.rain.fill"; scene = "rain"
        default: title = "Conditions unavailable"; symbol = "cloud"; scene = "cloudy"
        }
    }
}
public enum WeatherError: LocalizedError {
    case unsupported, locationNotFound, unavailable
    public var errorDescription: String? {
        switch self {
        case .unsupported: "I can show forecasts for the next 16 days and recent weather for the past 7 days. Please name a city and a date in that range."
        case .locationNotFound: "I couldn't find that location. Try the city followed by its state or country."
        case .unavailable: "Weather data is unavailable right now. Please try again shortly."
        }
    }
}
public enum WeatherClient {
    struct Places: Decodable { var results: [Place]? }
    struct Place: Decodable { var name: String; var admin1: String?; var country: String?; var country_code: String?; var latitude: Double; var longitude: Double; var timezone: String? }
    struct Forecast: Decodable {
        struct Current: Decodable { var time: Double; var temperature_2m: Double?; var apparent_temperature: Double?; var weather_code: Int?; var is_day: Int?; var relative_humidity_2m: Double?; var wind_speed_10m: Double? }
        struct Hourly: Decodable { var time: [Double]; var temperature_2m: [Double?]; var weather_code: [Int?]; var precipitation_probability: [Double?] }
        struct Daily: Decodable { var time: [Double]; var temperature_2m_max: [Double?]; var temperature_2m_min: [Double?]; var weather_code: [Int?]; var precipitation_probability_max: [Double?]; var wind_speed_10m_max: [Double?]; var uv_index_max: [Double?]; var sunrise: [Double?]; var sunset: [Double?] }
        var timezone: String; var current: Current?; var hourly: Hourly; var daily: Daily
    }
    static func get(_ url: URL, session: URLSession) async throws -> Data {
        var request = URLRequest(url: url); request.timeoutInterval = 25; request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), data.count < 1_000_000 else { throw WeatherError.unavailable }
        return data
    }
    public static func fetch(_ input: WeatherRequest, session: URLSession = .shared, useLocalUnits: Bool = false) async throws -> WeatherSnapshot {
        let input = try input.validated()
        var geo = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        geo.queryItems = [.init(name: "name", value: input.location), .init(name: "count", value: "1"), .init(name: "language", value: "en"), .init(name: "format", value: "json")]
        let places = try JSONDecoder().decode(Places.self, from: await get(geo.url!, session: session))
        guard let place = places.results?.first, place.latitude.isFinite, place.longitude.isFinite, (-90...90).contains(place.latitude), (-180...180).contains(place.longitude) else { throw WeatherError.locationNotFound }
        var request = input
        if useLocalUnits, place.country_code == "US" { request.unit = "fahrenheit" }
        return try await forecast(place: place, input: request, session: session)
    }
    public static func refresh(_ snapshot: WeatherSnapshot, session: URLSession = .shared) async throws -> WeatherSnapshot {
        guard snapshot.canRefresh(now: Date()) else { return snapshot }
        if let latitude = snapshot.latitude, let longitude = snapshot.longitude {
            let place = Place(name: snapshot.location, admin1: nil, country: nil, latitude: latitude, longitude: longitude, timezone: snapshot.timezone)
            return try await forecast(place: place, input: .init(location: snapshot.location, unit: snapshot.preferredUnit), session: session)
        }
        return try await fetch(.init(location: snapshot.location.components(separatedBy: ",")[0], unit: snapshot.preferredUnit), session: session)
    }
    private static func forecast(place: Place, input: WeatherRequest, session: URLSession) async throws -> WeatherSnapshot {
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        let past = max(0, -input.dayOffset)
        let values = ["latitude": String(place.latitude), "longitude": String(place.longitude), "timezone": "auto", "timeformat": "unixtime", "temperature_unit": "celsius", "wind_speed_unit": "kmh", "forecast_days": "16", "past_days": String(past), "current": "temperature_2m,apparent_temperature,weather_code,is_day,relative_humidity_2m,wind_speed_10m", "hourly": "temperature_2m,weather_code,precipitation_probability", "daily": "temperature_2m_max,temperature_2m_min,weather_code,precipitation_probability_max,wind_speed_10m_max,uv_index_max,sunrise,sunset"]
        url.queryItems = values.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) }
        return try decode(await get(url.url!, session: session), place: place, input: input, now: Date())
    }
    static func decode(_ data: Data, place: Place, input: WeatherRequest, now: Date) throws -> WeatherSnapshot {
        let forecast = try JSONDecoder().decode(Forecast.self, from: data), daily = forecast.daily, hourly = forecast.hourly
        func value<T>(_ array: [T?], _ index: Int) -> T? { array.indices.contains(index) ? array[index] : nil }
        let days: [WeatherDay] = daily.time.enumerated().compactMap { i, timestamp in
            guard timestamp.isFinite, let high = value(daily.temperature_2m_max, i), let low = value(daily.temperature_2m_min, i), high.isFinite, low.isFinite else { return nil }
            return .init(date: Date(timeIntervalSince1970: timestamp), high: high, low: low, code: value(daily.weather_code, i) ?? -1, precipitationProbability: value(daily.precipitation_probability_max, i), wind: value(daily.wind_speed_10m_max, i), uv: value(daily.uv_index_max, i), sunrise: value(daily.sunrise, i).map { Date(timeIntervalSince1970: $0) }, sunset: value(daily.sunset, i).map { Date(timeIntervalSince1970: $0) })
        }
        let hours: [WeatherHour] = hourly.time.enumerated().compactMap { i, timestamp in
            guard timestamp.isFinite, let temp = value(hourly.temperature_2m, i), temp.isFinite else { return nil }
            return .init(time: Date(timeIntervalSince1970: timestamp), temperature: temp, code: value(hourly.weather_code, i) ?? -1, precipitationProbability: value(hourly.precipitation_probability, i))
        }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: forecast.timezone) ?? .gmt
        let target = calendar.date(byAdding: .day, value: input.dayOffset, to: now)!
        guard let selected = days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: target) }) else { throw WeatherError.unavailable }
        var current: WeatherCurrent?
        if let raw = forecast.current, let temp = raw.temperature_2m, temp.isFinite {
            current = .init(time: Date(timeIntervalSince1970: raw.time), temperature: temp, feelsLike: raw.apparent_temperature ?? temp, code: raw.weather_code ?? -1, isDay: raw.is_day == 1, humidity: raw.relative_humidity_2m, wind: raw.wind_speed_10m)
        }
        let location = [place.name, place.admin1, place.country].compactMap { $0 }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")
        return .init(location: location, timezone: forecast.timezone, fetchedAt: now, preferredUnit: input.unit, latitude: place.latitude, longitude: place.longitude, liveToday: input.dayOffset == 0, selectedDay: selected, current: current, hours: hours, days: days)
    }
}
