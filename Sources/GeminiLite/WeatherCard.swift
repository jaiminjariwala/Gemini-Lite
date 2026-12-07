import SwiftUI
import GeminiLiteCore

struct WeatherCard: View {
    let snapshot: WeatherSnapshot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected: Int
    @State private var expanded: Bool
    @State private var fahrenheit: Bool
    init(snapshot: WeatherSnapshot) {
        self.snapshot = snapshot
        _expanded = State(initialValue: snapshot.presentation == .full)
        _selected = State(initialValue: min(max(0, snapshot.selectedDay), max(0, snapshot.days.count - 1)))
        _fahrenheit = State(initialValue: snapshot.preferredUnit == "fahrenheit")
    }
    private var day: WeatherDay { snapshot.days[selected] }
    private var current: WeatherCurrent? { snapshot.isToday(day) ? snapshot.current : nil }
    private var condition: WeatherCondition { WeatherCondition(code: current?.code ?? day.code, isDay: current?.isDay ?? true) }
    private var ink: Color { Color(red: 0.12, green: 0.14, blue: 0.16) }
    private var muted: Color { Color(red: 0.22, green: 0.43, blue: 0.46) }
    private var sky: Color { Color(red: 0.95, green: 0.98, blue: 0.99) }
    private func temperature(_ value: Double) -> String { snapshot.temperature(value, fahrenheit: fahrenheit) }
    private func date(_ value: Date, _ format: String) -> String {
        let f = DateFormatter(); f.timeZone = snapshot.calendar.timeZone; f.dateFormat = format; return f.string(from: value)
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
                            Text(temperature(current?.temperature ?? day.high)).font(.ui(size: 56, weight: .medium)).tracking(-2).monospacedDigit()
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
                    HStack(spacing: 9) {
                        if let current {
                            hourCell(temperature(current.temperature), symbol: WeatherCondition(code: current.code, isDay: current.isDay), label: "Now", chance: nil)
                        }
                        ForEach(Array(hours.prefix(16))) { hour in
                            hourCell(temperature(hour.temperature), symbol: WeatherCondition(code: hour.code, isDay: isDaytime(hour.time)), label: date(hour.time, "ha").lowercased(), chance: hour.precipitationProbability)
                        }
                        if hours.isEmpty { Text("Hourly forecast unavailable").font(.ui(size: 13)).foregroundStyle(.secondary) }
                    }
                }
            }.padding(18).padding(.bottom, 170)
                .background(alignment: .bottom) {
                    illustration.frame(height: 190)
                        .accessibilityHidden(true)
                }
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
                                .background(selected == index ? Color.white.opacity(0.8) : .clear, in: RoundedRectangle(cornerRadius: 11))
                                .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected == index ? Color.black.opacity(0.28) : .clear, lineWidth: 0.75))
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
            Button { withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(expanded ? "Show less" : "Full forecast")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .medium))
                }.font(.ui(size: 13, weight: .medium)).foregroundStyle(muted)
                    .padding(.horizontal, 20).padding(.vertical, 14)
            }.buttonStyle(.plain)

        }
        .foregroundStyle(ink)
        .background(sky, in: RoundedRectangle(cornerRadius: 17))
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(Design.border, lineWidth: 0.8))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain).accessibilityLabel("Weather for \(snapshot.location)")
        .help("Forecast: Open-Meteo. Illustration: Oddfellows × Google. Fetched \(date(snapshot.fetchedAt, "MMM d, h:mm a")).")
    }
    private var illustration: some View {
        Group {
            if let url = Bundle.module.url(forResource: condition.scene + "-motion", withExtension: "mp4", subdirectory: "Weather") {
                GeometryReader { geometry in
                    let poster = Bundle.module.url(forResource: condition.scene + "-poster", withExtension: "jpg", subdirectory: "Weather")
                    ZStack(alignment: .bottom) {
                        if let poster, let image = NSImage(contentsOf: poster) {
                            Image(nsImage: image).resizable().scaledToFit()
                                .frame(width: geometry.size.width, height: min(geometry.size.height, geometry.size.width * image.size.height / image.size.width))
                                .mask(sceneFeather)
                                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottom)
                        }
                        WeatherMotion(url: url, poster: poster, playing: !reduceMotion && scenePhase == .active, staticFrame: reduceMotion)
                    }
                }
            } else if let url = Bundle.module.url(forResource: condition.scene == "cloudy" ? "sunny" : condition.scene, withExtension: "jpg", subdirectory: "Weather"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFit().mask(sceneFeather)
            }
        }
    }
    private var sceneFeather: LinearGradient {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.22), .init(color: .white, location: 0.78), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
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
