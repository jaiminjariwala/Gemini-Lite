import SwiftUI
import GeminiLiteCore

/// Original Google weather artwork, rasterized from the supplied SVGs at 4×.
/// Cache the decoded images because each forecast uses many repeated icons.
struct WeatherSymbol: View {
    let condition: WeatherCondition
    var dark = false
    private static let images: [String: NSImage] = {
        let names = ["clear_day", "clear_night", "mostly_clear_night", "partly_cloudy_day", "partly_cloudy_night", "cloudy", "haze_fog_dust_smoke", "drizzle", "showers_rain", "heavy_rain", "scattered_showers_day", "scattered_showers_night", "snow_showers_snow", "heavy_snow", "flurries", "isolated_tstorms", "strong_tstorms", "not_available"]
        var result: [String: NSImage] = [:]
        for theme in ["light", "dark"] {
            for name in names {
                if let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Weather/Icons/" + theme), let image = NSImage(contentsOf: url) {
                    result[theme + "/" + name] = image
                }
            }
        }
        return result
    }()
    var body: some View {
        if let image = Self.images[(dark ? "dark/" : "light/") + condition.iconName] {
            Image(nsImage: image).resizable().scaledToFit()
        }
    }
}
