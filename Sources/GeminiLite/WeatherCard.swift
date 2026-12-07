import SwiftUI
import GeminiLiteCore

struct WeatherCard: View {
    let snapshot: WeatherSnapshot
    @State private var selected: Int
    @State private var fahrenheit: Bool
    init(snapshot: WeatherSnapshot) {
        self.snapshot = snapshot
        _selected = State(initialValue: min(max(0, snapshot.selectedDay), max(0, snapshot.days.count - 1)))
        _fahrenheit = State(initialValue: snapshot.preferredUnit == "fahrenheit")
    }
    private var day: WeatherDay { snapshot.days[selected] }
    private var current: WeatherCurrent? { snapshot.isToday(day) ? snapshot.current : nil }
    private var condition: WeatherCondition { WeatherCondition(code: current?.code ?? day.code, isDay: current?.isDay ?? true) }
    private var darkScene: Bool { ["night", "rain", "snow"].contains(condition.scene) }
    private var ink: Color { darkScene ? .white.opacity(0.94) : Design.text }
    private var muted: Color { darkScene ? .white.opacity(0.65) : Design.muted }
    private var sky: Color {
        switch condition.scene {
        case "night": Color(red: 0.12, green: 0.16, blue: 0.20)
        case "rain": Color(red: 0.12, green: 0.17, blue: 0.25)
        case "snow": Color(red: 0.13, green: 0.19, blue: 0.28)
        default: Color(red: 0.94, green: 0.98, blue: 0.99)
        }
    }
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
                        Text(snapshot.location).font(.ui(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        Text(date(day.date, "EEEE, MMM d")).font(.ui(size: 10)).foregroundStyle(muted)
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
                        Text(current == nil ? "Forecast" : "Now").font(.ui(size: 11)).foregroundStyle(muted)
                        HStack(alignment: .center, spacing: 12) {
                            Text(temperature(current?.temperature ?? day.high)).font(.ui(size: 48, weight: .medium)).tracking(-2).monospacedDigit()
                            weatherIcon(condition, size: 35)
                        }
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(condition.title).font(.ui(size: 12, weight: .medium))
                        if let current { Text("Feels like \(temperature(current.feelsLike))").font(.ui(size: 11)).foregroundStyle(muted) }
                        Text("H: \(temperature(day.high))  L: \(temperature(day.low))").font(.ui(size: 11)).foregroundStyle(muted)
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
                        if hours.isEmpty { Text("Hourly forecast unavailable").font(.ui(size: 10)).foregroundStyle(.secondary) }
                    }
                }
            }.padding(18).padding(.bottom, 190)
                .background(alignment: .bottom) {
                    illustration.frame(height: 230)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.42), .init(color: .white, location: 0.84), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .accessibilityHidden(true)
                }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(snapshot.days.enumerated()), id: \.element.id) { index, item in
                        Button { selected = index } label: {
                            VStack(spacing: 8) {
                                Text(snapshot.isToday(item) ? "Today" : date(item.date, "EEE")).font(.ui(size: 10, weight: selected == index ? .medium : .regular))
                                weatherIcon(WeatherCondition(code: item.code, isDay: true), size: 20)
                                Text("\(temperature(item.high))/\(temperature(item.low))").font(.ui(size: 10)).monospacedDigit()
                            }.frame(width: 58).padding(.vertical, 10)
                                .background(selected == index ? Color.white.opacity(darkScene ? 0.10 : 0.8) : .clear, in: RoundedRectangle(cornerRadius: 11))
                                .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected == index ? (darkScene ? Color.white.opacity(0.4) : Color.black.opacity(0.28)) : .clear, lineWidth: 0.75))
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
            HStack(alignment: .firstTextBaseline) {
                Text("\(Date().timeIntervalSince(snapshot.fetchedAt) > 900 ? "Saved forecast" : "Fetched") · \(date(snapshot.fetchedAt, "MMM d, h:mm a"))").font(.ui(size: 9)).foregroundStyle(muted)
                Spacer(minLength: 4)
                Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!).font(.ui(size: 9)).foregroundStyle(muted)
            }.padding(.horizontal, 18).padding(.bottom, 7)
            HStack { Spacer(); Link("Artwork: Oddfellows × Google", destination: URL(string: "https://oddfellows.tv/work/weatherfroggy")!).font(.ui(size: 8)).foregroundStyle(muted) }.padding(.horizontal, 18).padding(.bottom, 12)
        }
        .foregroundStyle(ink)
        .background(sky, in: RoundedRectangle(cornerRadius: 17))
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(darkScene ? Color.white.opacity(0.12) : Design.border, lineWidth: 0.8))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain).accessibilityLabel("Weather for \(snapshot.location)")
    }
    private var illustration: some View {
        GeometryReader { geometry in
            if let url = Bundle.module.url(forResource: condition.scene == "cloudy" ? "sunny" : condition.scene, withExtension: "jpg", subdirectory: "Weather"), let image = NSImage(contentsOf: url) {
                let scale = max(geometry.size.width / image.size.width, geometry.size.height / image.size.height)
                let width = image.size.width * scale, height = image.size.height * scale
                let focal: CGFloat = condition.scene == "rain" ? 0.34 : condition.scene == "night" ? 0.52 : condition.scene == "snow" ? 0.58 : 0.28
                let crop = max(0, min(width - geometry.size.width, width * focal - geometry.size.width / 2))
                Image(nsImage: image).resizable().frame(width: width, height: height)
                    .offset(x: -crop, y: geometry.size.height - height)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading).clipped()
            } else {
                LinearGradient(colors: [.blue.opacity(0.15), .green.opacity(0.18)], startPoint: .top, endPoint: .bottom)
            }
        }
    }
    private func unitButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.ui(size: 11, weight: active ? .semibold : .regular)).foregroundStyle(active ? ink : muted).padding(5) }.buttonStyle(.plain).accessibilityLabel("Use \(title == "°C" ? "Celsius" : "Fahrenheit")")
    }
    private func weatherIcon(_ value: WeatherCondition, size: CGFloat) -> some View {
        let sun = Color(red: 0.98, green: 0.70, blue: 0.20), cloud = Color(red: 0.79, green: 0.84, blue: 0.88), rain = Color(red: 0.43, green: 0.66, blue: 0.84)
        let primary = value.symbol.contains("cloud") ? cloud : sun
        let secondary = value.symbol.contains("sun") || value.symbol.contains("bolt") ? sun : rain
        return Image(systemName: value.symbol).symbolRenderingMode(.palette).foregroundStyle(primary.gradient, secondary.gradient, rain.gradient).font(.system(size: size)).frame(height: size + 3).accessibilityLabel(value.title)
    }
    private func hourCell(_ temp: String, symbol: WeatherCondition, label: String, chance: Double?) -> some View {
        VStack(spacing: 9) {
            Text(temp).font(.ui(size: 12, weight: .medium)).monospacedDigit()
            weatherIcon(symbol, size: 20)
            Text(label).font(.ui(size: 10)).foregroundStyle(muted)
            Text(chance.map { "\(Int($0.rounded()))%" } ?? " ").font(.ui(size: 8)).foregroundStyle(muted)
        }.frame(width: 47)
    }
    private func metric(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 7) { Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(Color(red: 0.39, green: 0.57, blue: 0.68)).frame(width: 16); Text(title).font(.ui(size: 10)).foregroundStyle(muted); Text(value).font(.ui(size: 10, weight: .medium)).monospacedDigit() }
    }
    private func isDaytime(_ time: Date) -> Bool {
        guard let item = snapshot.days.first(where: { snapshot.calendar.isDate($0.date, inSameDayAs: time) }), let rise = item.sunrise, let set = item.sunset else { return true }
        return time >= rise && time < set
    }
}
