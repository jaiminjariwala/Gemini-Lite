import Foundation

public enum WeatherRefreshPolicy {
    public static let interval: TimeInterval = 15 * 60
    public static let retryInterval: TimeInterval = 5 * 60
    public static func shouldAttempt(lastAttempt: Date?, now: Date) -> Bool { lastAttempt.map { now.timeIntervalSince($0) >= retryInterval } ?? true }
}
extension WeatherSnapshot {
    public var followsToday: Bool { liveToday ?? (!days.isEmpty && calendar.isDate(selected.date, inSameDayAs: fetchedAt)) }
    public var refreshKey: String {
        if let latitude, let longitude { return String(format: "%.4f,%.4f", latitude, longitude) }
        return location.lowercased()
    }
    public func canRefresh(now: Date) -> Bool {
        guard !days.isEmpty else { return false }
        return followsToday || calendar.startOfDay(for: selected.date) >= calendar.startOfDay(for: now)
    }
    public func replacing(with fresh: WeatherSnapshot, now: Date) -> WeatherSnapshot {
        var result = fresh
        let target = followsToday ? now : selected.date
        guard let index = fresh.days.firstIndex(where: { fresh.calendar.isDate($0.date, inSameDayAs: target) }) else { return self }
        result.selectedDay = index; result.liveToday = followsToday; result.presentation = presentation; result.preferredUnit = preferredUnit
        return result
    }
}
