import SwiftUI
import GeminiLiteCore

// Vector weather artwork shares the warm sun, soft cloud, and blue accents
// across the hero, hourly strip, and daily forecast.
struct WeatherSymbol: View {
    let condition: WeatherCondition
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 48
            context.scaleBy(x: scale, y: scale)
            let symbol = condition.symbol
            let cloud = symbol.contains("cloud")
            if symbol.contains("sun") || symbol.contains("moon") {
                let center = CGPoint(x: cloud ? 17 : 24, y: cloud ? 17 : 24)
                if symbol.contains("moon") {
                    var moon = Path()
                    moon.move(to: CGPoint(x: center.x + 7, y: center.y - 15))
                    moon.addCurve(to: CGPoint(x: center.x + 14, y: center.y + 9), control1: CGPoint(x: center.x - 8, y: center.y - 5), control2: CGPoint(x: center.x, y: center.y + 13))
                    moon.addCurve(to: CGPoint(x: center.x + 7, y: center.y - 15), control1: CGPoint(x: center.x - 22, y: center.y + 23), control2: CGPoint(x: center.x - 24, y: center.y - 16))
                    context.fill(moon, with: .color(Color(red: 0.97, green: 0.73, blue: 0.28)))
                    context.fill(Path(ellipseIn: CGRect(x: 32, y: 9, width: 4, height: 4)), with: .color(.blue.opacity(0.5)))
                } else {
                    var rays = Path()
                    for i in 0..<8 {
                        let a = Double(i) * .pi / 4
                        rays.move(to: CGPoint(x: center.x + cos(a) * 16, y: center.y + sin(a) * 16))
                        rays.addLine(to: CGPoint(x: center.x + cos(a) * 20, y: center.y + sin(a) * 20))
                    }
                    context.stroke(rays, with: .color(Color(red: 1, green: 0.76, blue: 0.30)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    context.fill(Path(ellipseIn: CGRect(x: center.x - 11, y: center.y - 11, width: 22, height: 22)), with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.80, blue: 0.35), Color(red: 0.95, green: 0.68, blue: 0.23)]), startPoint: CGPoint(x: 12, y: 8), endPoint: CGPoint(x: 32, y: 38)))
                }
            }
            if cloud {
                var p = Path()
                p.addRoundedRect(in: CGRect(x: 5, y: 23, width: 38, height: 15), cornerSize: CGSize(width: 8, height: 8))
                p.addEllipse(in: CGRect(x: 11, y: 14, width: 19, height: 20))
                p.addEllipse(in: CGRect(x: 23, y: 10, width: 20, height: 25))
                context.fill(p, with: .linearGradient(Gradient(colors: [Color(red: 0.88, green: 0.90, blue: 0.91), Color(red: 0.66, green: 0.70, blue: 0.73)]), startPoint: CGPoint(x: 15, y: 10), endPoint: CGPoint(x: 28, y: 40)))
                if symbol.contains("rain") || symbol.contains("drizzle") {
                    var drops = Path()
                    for x in [14.0, 25, 36] { drops.move(to: CGPoint(x: x, y: 40)); drops.addLine(to: CGPoint(x: x - 2, y: 46)) }
                    context.stroke(drops, with: .color(.blue.opacity(0.65)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                } else if symbol.contains("snow") {
                    var flakes = Path()
                    for x in [14.0, 28, 39] { for i in 0..<3 { let a = Double(i) * .pi / 3; flakes.move(to: CGPoint(x: x - cos(a) * 4, y: 43 - sin(a) * 4)); flakes.addLine(to: CGPoint(x: x + cos(a) * 4, y: 43 + sin(a) * 4)) } }
                    context.stroke(flakes, with: .color(.gray), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                } else if symbol.contains("fog") {
                    var fog = Path()
                    for y in [39.0, 44] { fog.move(to: CGPoint(x: 8, y: y)); fog.addLine(to: CGPoint(x: 40, y: y)) }
                    context.stroke(fog, with: .color(.gray.opacity(0.6)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
                if symbol.contains("bolt") {
                    var bolt = Path(); bolt.move(to: CGPoint(x: 25, y: 28)); bolt.addLines([CGPoint(x: 19, y: 39), CGPoint(x: 26, y: 38), CGPoint(x: 23, y: 47), CGPoint(x: 34, y: 33), CGPoint(x: 27, y: 34)]); bolt.closeSubpath()
                    context.fill(bolt, with: .color(.yellow))
                }
            }
        }
    }
}

struct WeatherAtmosphere: View {
    let scene: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion || phase != .active)) { timeline in
            Canvas { context, size in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                if scene == "rain" || scene == "snow" {
                    for i in 0..<32 {
                        let x = (Double(i * 47) + time * (scene == "snow" ? 5 : -12)).truncatingRemainder(dividingBy: size.width + 20)
                        let y = (Double(i * 31) + time * (scene == "snow" ? 18 : 110)).truncatingRemainder(dividingBy: size.height + 20)
                        let point = CGPoint(x: x < 0 ? x + size.width + 20 : x, y: y)
                        if scene == "snow" { context.fill(Path(ellipseIn: CGRect(x: point.x, y: point.y, width: 3, height: 3)), with: .color(.white.opacity(0.65))) }
                        else { var rain = Path(); rain.move(to: point); rain.addLine(to: CGPoint(x: point.x - 3, y: point.y + 10)); context.stroke(rain, with: .color(.white.opacity(0.22)), lineWidth: 1) }
                    }
                } else {
                    for i in 0..<7 {
                        let x = Double(i) * size.width / 7 + sin(time * 0.24 + Double(i)) * 12
                        let y = size.height * (0.35 + Double(i % 3) * 0.16) + cos(time * 0.3 + Double(i)) * 5
                        let opacity = 0.12 + (sin(time * 0.7 + Double(i * 2)) + 1) * 0.10
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 3)), with: .color((scene == "night" ? Color.yellow : .white).opacity(opacity)))
                    }
                }
            }
        }.accessibilityHidden(true)
    }
}
