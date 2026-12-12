import SwiftUI
import ImageIO
import GeminiLiteCore

// Serialize cold decodes and reuse the pixels when returning to a conversation.
actor WeatherArtwork {
    static let shared = WeatherArtwork()
    private let cache = NSCache<NSString, CGImage>()

    init() { cache.totalCostLimit = 48 * 1024 * 1024 }

    func image(for name: String) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let cached = cache.object(forKey: name as NSString) { return cached }
        guard let url = Bundle.module.url(forResource: name, withExtension: "jpg", subdirectory: "Weather/Scenes"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        cache.setObject(image, forKey: name as NSString, cost: image.bytesPerRow * image.height)
        return image
    }
}

struct WeatherCard: View {
    let snapshot: WeatherSnapshot
    var refreshing = false
    var refreshError: String?
    var onRefresh: () -> Void = {}
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 7) {
                WeatherCardContent(snapshot: snapshot, now: context.date)
                HStack(spacing: 6) {
                    Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                    Text("· updated \(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened))")
                    Spacer()
                    if refreshing { ProgressView().controlSize(.mini) }
                    else if snapshot.canRefresh(now: context.date) { Button(action: onRefresh) { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).help("Refresh weather") }
                }.font(.ui(size: 11)).foregroundStyle(Design.muted).padding(.horizontal, 5)
                if let refreshError { Text(refreshError).font(.ui(size: 11)).foregroundStyle(Design.muted) }
            }
        }
    }
}

struct WeatherCardContent: View {
    let snapshot: WeatherSnapshot
    let now: Date
    @State private var selected: Int
    @State private var expanded: Bool
    @State private var fahrenheit: Bool
    init(snapshot: WeatherSnapshot, now: Date) {
        self.snapshot = snapshot
        self.now = now
        _expanded = State(initialValue: snapshot.presentation == .full)
        _selected = State(initialValue: min(max(0, snapshot.selectedDay), max(0, snapshot.days.count - 1)))
        _fahrenheit = State(initialValue: snapshot.preferredUnit == "fahrenheit")
    }
    private var day: WeatherDay { snapshot.days[min(max(0, selected), snapshot.days.count - 1)] }
    private var current: WeatherCurrent? { snapshot.isToday(day, now: now) ? snapshot.current : nil }
    private var condition: WeatherCondition { WeatherCondition(code: current?.code ?? day.code, isDay: scene.period != .night) }
    private var scene: WeatherScene { WeatherScene.select(snapshot: snapshot, day: day, now: now) }
    private var darkScene: Bool { scene.isDark }
    private var skyComponents: (Double, Double, Double) {
        darkScene ? (0.039, 0.055, 0.078) : condition.scene == "snow" ? (0.960, 0.965, 0.970) : (0.965, 0.978, 0.992)
    }
    private var ink: Color { darkScene ? Color(red: 0.91, green: 0.93, blue: 0.97) : Color(red: 0.06, green: 0.15, blue: 0.20) }
    private var muted: Color { darkScene ? Color(red: 0.72, green: 0.77, blue: 0.84) : Color(red: 0.34, green: 0.40, blue: 0.44) }
    private var sky: Color { Color(.sRGB, red: skyComponents.0, green: skyComponents.1, blue: skyComponents.2, opacity: 1) }
    private func temperature(_ value: Double) -> String { snapshot.temperature(value, fahrenheit: fahrenheit) }
    private static let formatters: NSCache<NSString, DateFormatter> = {
        let cache = NSCache<NSString, DateFormatter>()
        cache.countLimit = 64
        return cache
    }()
    private func date(_ value: Date, _ format: String) -> String {
        let key = "\(Locale.current.identifier)/\(snapshot.timezone)/\(format)" as NSString
        if let cached = Self.formatters.object(forKey: key) { return cached.string(from: value) }
        let formatter = DateFormatter()
        formatter.timeZone = snapshot.calendar.timeZone
        formatter.dateFormat = format
        Self.formatters.setObject(formatter, forKey: key)
        return formatter.string(from: value)
    }
    private var hours: [WeatherHour] {
        if let current { return snapshot.hours.filter { $0.time > current.time } }
        return snapshot.hours.filter { snapshot.calendar.isDate($0.time, inSameDayAs: day.date) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(snapshot.location).font(.ui(size: 15, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        Text(date(day.date, "EEEE, MMM d")).font(.ui(size: 13)).foregroundStyle(muted)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 0) {
                        unitButton("°C", active: !fahrenheit) { fahrenheit = false }
                        Text("·").foregroundStyle(.tertiary)
                        unitButton("°F", active: fahrenheit) { fahrenheit = true }
                    }
                }
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current == nil ? "Forecast" : "Now").font(.ui(size: 13)).foregroundStyle(muted)
                        HStack(alignment: .center, spacing: 12) {
                            Text(temperature(current?.temperature ?? day.high))
                                .font(.ui(size: 56, weight: .medium)).tracking(-2).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.75)
                            weatherIcon(condition, size: 35)
                        }
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(condition.title).font(.ui(size: 15, weight: .medium))
                        if let current { Text("Feels like \(temperature(current.feelsLike))").font(.ui(size: 13)).foregroundStyle(muted) }
                        Text("H: \(temperature(day.high))  L: \(temperature(day.low))").font(.ui(size: 13)).foregroundStyle(muted)
                    }.multilineTextAlignment(.trailing)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 9) {
                        if let current {
                            hourCell(temperature(current.temperature), symbol: WeatherCondition(code: current.code, isDay: current.isDay), label: "Now", chance: nil)
                        }
                        ForEach(Array(hours.prefix(16))) { hour in
                            hourCell(temperature(hour.temperature), symbol: WeatherCondition(code: hour.code, isDay: isDaytime(hour.time)), label: date(hour.time, "ha").lowercased(), chance: hour.precipitationProbability)
                        }
                        if hours.isEmpty { Text("Hourly forecast unavailable").font(.ui(size: 13)).foregroundStyle(.secondary) }
                    }
                }.frame(height: 106)
            }.padding(18).padding(.bottom, -8)
            illustration
            if expanded {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(snapshot.days.enumerated()), id: \.element.id) { index, item in
                        Button { selected = index } label: {
                            VStack(spacing: 8) {
                                Text(snapshot.isToday(item) ? "Today" : date(item.date, "EEE")).font(.ui(size: 13, weight: selected == index ? .medium : .regular))
                                weatherIcon(WeatherCondition(code: item.code, isDay: true), size: 25)
                                Text("\(temperature(item.high))/\(temperature(item.low))").font(.ui(size: 13)).monospacedDigit()
                            }.frame(width: 72).padding(.vertical, 10)
                                .background(selected == index ? Color.white.opacity(darkScene ? 0.08 : 0.8) : .clear, in: RoundedRectangle(cornerRadius: 11))
                        }.buttonStyle(.plain).accessibilityLabel("Forecast for \(date(item.date, "EEEE MMMM d"))").accessibilityAddTraits(selected == index ? .isSelected : [])
                    }
                }.padding(.horizontal, 14).padding(.vertical, 10)
            }
            VStack(spacing: 11) {
                HStack {
                    metric("drop", "Precipitation", day.precipitationProbability.map { "\(Int($0.rounded()))%" } ?? "—")
                    Spacer(minLength: 10)
                    metric("wind", current == nil ? "Max wind" : "Wind now", (current?.wind ?? day.wind).map { "\(Int(($0 * (fahrenheit ? 0.621371 : 1)).rounded())) \(fahrenheit ? "mph" : "km/h")" } ?? "—")
                }
                HStack {
                    metric("sun.max", "Max UV", day.uv.map { String(format: "%.1f", $0) } ?? "—")
                    Spacer(minLength: 10)
                    metric("sunset", "Sunset", day.sunset.map { date($0, "h:mm a") } ?? "—")
                }
            }.padding(.horizontal, 18).padding(.top, 3).padding(.bottom, 15)
            }


        }
        .foregroundStyle(ink)
        .background(sky, in: RoundedRectangle(cornerRadius: 17))
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: snapshot.fetchedAt) { _, _ in selected = min(max(0, snapshot.selectedDay), max(0, snapshot.days.count - 1)) }
        .accessibilityElement(children: .contain).accessibilityLabel("Weather for \(snapshot.location)")
        .help("Forecast: Open-Meteo. Froggy references: Oddfellows × Google. Fetched \(date(snapshot.fetchedAt, "MMM d, h:mm a")).")
    }
    @State private var banner: (name: String, image: CGImage)?
    private var illustration: some View {
        let scene = self.scene
        return GeometryReader { geometry in
            if let banner, banner.name == scene.resource {
                let artwork = banner.image
                let ratio = CGFloat(artwork.width) / CGFloat(artwork.height)
                let height = max(geometry.size.width / ratio, geometry.size.height * 0.93)
                let width = height * ratio
                let left = min(0, max(geometry.size.width - width,
                    geometry.size.width * 0.42 - width * scene.subjectX))
                let unusedHeight = geometry.size.height - height
                let top = unusedHeight >= 0 ? unusedHeight * 0.55 : unusedHeight * 0.35
                let start = max(0, top / geometry.size.height)
                let end = min(1, (top + height) / geometry.size.height)
                let fade = (end - start) * (darkScene ? 0.20 : 0.28)
                Image(decorative: artwork, scale: 1)
                    .resizable()
                    .frame(width: width, height: height)
                    .position(x: left + width / 2, y: top + height / 2)
                    .clipped()
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: start),
                            .init(color: .black.opacity(0.10), location: start + fade * 0.25),
                            .init(color: .black.opacity(0.50), location: start + fade * 0.52),
                            .init(color: .black.opacity(0.88), location: start + fade * 0.79),
                            .init(color: .black, location: start + fade),
                            .init(color: .black, location: end - 0.18),
                            .init(color: .black.opacity(0.65), location: end - 0.09),
                            .init(color: .clear, location: end)
                        ], startPoint: .top, endPoint: .bottom)
                    }
            }
        }
        .task(id: scene.resource) {
            guard banner?.name != scene.resource,
                  let image = await WeatherArtwork.shared.image(for: scene.resource),
                  !Task.isCancelled else { return }
            banner = (scene.resource, image)
        }
        .accessibilityHidden(true)
        .aspectRatio(3, contentMode: .fit)
        .padding(.bottom, 26)
        .background(sky)
        .overlay(alignment: .bottomLeading) {
            forecastToggle.padding(.leading, 18).padding(.bottom, 12)
        }
    }
    private var forecastToggle: some View {
            Button { withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(expanded ? "Show less" : "Full forecast")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .medium))
                }.font(.ui(size: 13, weight: .medium)).foregroundStyle(ink)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
    }
    private func unitButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.ui(size: 13, weight: active ? .semibold : .regular)).foregroundStyle(active ? ink : muted).padding(5) }.buttonStyle(.plain).accessibilityLabel("Use \(title == "°C" ? "Celsius" : "Fahrenheit")")
    }
    private func weatherIcon(_ value: WeatherCondition, size: CGFloat) -> some View {
        WeatherSymbol(condition: value).frame(width: size * 1.2, height: size + 3).accessibilityLabel(value.title)
    }
    private func hourCell(_ temp: String, symbol: WeatherCondition, label: String, chance: Double?) -> some View {
        VStack(spacing: 9) {
            Text(temp).font(.ui(size: 15, weight: .medium)).monospacedDigit()
            weatherIcon(symbol, size: 25)
            Text(label).font(.ui(size: 13)).foregroundStyle(muted)
            Text(chance.map { "\(Int($0.rounded()))%" } ?? " ").font(.ui(size: 11)).foregroundStyle(muted)
        }.frame(width: 58)
    }
    private func metric(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 7) { Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(Color(red: 0.39, green: 0.57, blue: 0.68)).frame(width: 16); Text(title).font(.ui(size: 13)).foregroundStyle(muted); Text(value).font(.ui(size: 13, weight: .medium)).monospacedDigit() }
    }
    private func isDaytime(_ time: Date) -> Bool {
        guard let item = snapshot.days.first(where: { snapshot.calendar.isDate($0.date, inSameDayAs: time) }), let rise = item.sunrise, let set = item.sunset else { return true }
        return time >= rise && time < set
    }
}
