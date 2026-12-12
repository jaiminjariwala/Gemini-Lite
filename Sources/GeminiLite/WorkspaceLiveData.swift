import Foundation
import GeminiLiteCore

extension WorkspaceStore {
    func startWeatherUpdates() {
        weatherUpdateTask?.cancel()
        weatherUpdateTask = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }
                await self?.refreshSavedWeather()
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }
    func checkLiveWeather() { Task { [weak self] in await self?.refreshSavedWeather() } }
    func refreshWeatherNow(_ id: UUID) { Task { [weak self] in await self?.refreshSavedWeather(forceID: id) } }
    /// Reads the current active turns, not a stale saved copy. Inactive chats are
    /// refreshed too; apply by stable IDs after network suspension/deletion.
    func refreshSavedWeather(forceID: UUID? = nil, now: Date = Date()) async {
        var groups: [String: [(UUID, UUID, WeatherSnapshot)]] = [:]
        for chat in conversations {
            let messages = chat.id == activeID ? turns : chat.turns
            for turn in messages {
                guard let weather = turn.weather, weather.canRefresh(now: now),
                      forceID == turn.id || now.timeIntervalSince(weather.fetchedAt) >= WeatherRefreshPolicy.interval else { continue }
                groups[weather.refreshKey, default: []].append((chat.id, turn.id, weather))
            }
        }
        for (key, entries) in groups {
            guard !weatherRequestsInFlight.contains(key),
                  forceID != nil || WeatherRefreshPolicy.shouldAttempt(lastAttempt: weatherLastAttempt[key], now: now) else { continue }
            weatherRequestsInFlight.insert(key); weatherLastAttempt[key] = now
            weatherRefreshing.formUnion(entries.map { $0.1 })
            do {
                let fresh = try await WeatherClient.refresh(entries[0].2, session: weatherSession)
                try Task.checkCancellation()
                for (chatID, turnID, original) in entries {
                    if chatID == activeID, let i = turns.firstIndex(where: { $0.id == turnID }), turns[i].weather == original {
                        turns[i].weather = original.replacing(with: fresh, now: now)
                        // A generated narrative can become stale after a shower or
                        // midnight; keep the summary consistent with the new card.
                        turns[i].text = turns[i].weather?.fallbackAnswer() ?? turns[i].text
                    } else if chatID != activeID, let c = conversations.firstIndex(where: { $0.id == chatID }), let i = conversations[c].turns.firstIndex(where: { $0.id == turnID }), conversations[c].turns[i].weather == original {
                        conversations[c].turns[i].weather = original.replacing(with: fresh, now: now)
                        conversations[c].turns[i].text = conversations[c].turns[i].weather?.fallbackAnswer() ?? conversations[c].turns[i].text
                    }
                    weatherRefreshErrors[turnID] = nil
                }
                persist()
            } catch is CancellationError {
                weatherRefreshing.subtract(entries.map { $0.1 }); weatherRequestsInFlight.remove(key); return
            } catch {
                for (_, id, _) in entries { weatherRefreshErrors[id] = "Refresh unavailable. Showing the last successful forecast." }
            }
            weatherRefreshing.subtract(entries.map { $0.1 }); weatherRequestsInFlight.remove(key)
        }
    }
    func refreshStatistics(_ id: UUID) {
        guard !statisticsRefreshing.contains(id), let snapshot = turns.first(where: { $0.id == id })?.statistics,
              let request = snapshot.request, let chatID = activeID else { return }
        let config = connection, token = sessionToken
        statisticsRefreshing.insert(id)
        Task {
            defer { statisticsRefreshing.remove(id) }
            do {
                let fresh = try await StatisticsClient.fetch(request, connection: config, token: token, session: cloudSession)
                if activeID == chatID, let i = turns.firstIndex(where: { $0.id == id }) { turns[i].statistics = fresh; turns[i].text = fresh.summary }
                else if let c = conversations.firstIndex(where: { $0.id == chatID }), let i = conversations[c].turns.firstIndex(where: { $0.id == id }) { conversations[c].turns[i].statistics = fresh; conversations[c].turns[i].text = fresh.summary }
                statisticsRefreshErrors[id] = nil; persist()
            } catch { statisticsRefreshErrors[id] = "Couldn't refresh the source: \(error.localizedDescription)" }
        }
    }
}
