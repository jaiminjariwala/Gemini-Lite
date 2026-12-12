import Foundation

public enum LocalDataRequest {
    private static let countries = [
        "india": "IND", "china": "CHN", "usa": "USA", "us": "USA", "u.s.": "USA",
        "united states": "USA", "united states of america": "USA", "uk": "GBR",
        "united kingdom": "GBR", "germany": "DEU", "japan": "JPN", "france": "FRA",
        "canada": "CAN", "italy": "ITA", "brazil": "BRA", "australia": "AUS",
        "mexico": "MEX", "south korea": "KOR", "south africa": "ZAF", "indonesia": "IDN"
    ]
    private static let indicators = [
        "gdp": ["NY.GDP.MKTP.CD"], "nominal gdp": ["NY.GDP.MKTP.CD"],
        "gdp per capita": ["NY.GDP.PCAP.CD"], "real gdp": ["NY.GDP.MKTP.KD"],
        "population": ["SP.POP.TOTL"], "gdp and population": ["NY.GDP.MKTP.CD", "SP.POP.TOTL"],
        "inflation": ["FP.CPI.TOTL.ZG"], "life expectancy": ["SP.DYN.LE00.IN"]
    ]
    private static let weatherPattern = try! NSRegularExpression(
        pattern: #"^(?:(?:what(?:'s| is) (?:the )?|show (?:me )?(?:the )?))?(?:full )?(?:weather(?: forecast)?|forecast)(?: (today|tomorrow|this week))? (?:in|for) ([\p{L}\p{M}][\p{L}\p{M} .'’-]{1,69}?)(?: (today|tomorrow|this week))?$"#,
        options: .caseInsensitive
    )
    private static let statisticsPattern = try! NSRegularExpression(
        pattern: #"^compare (.+?) (nominal gdp|gdp per capita|real gdp|gdp and population|gdp|population|inflation|life expectancy)(?: (?:over the )?(?:last|past) ([0-9]{1,2}) years| in ([0-9]{4}))?$"#,
        options: .caseInsensitive
    )
    public static func reply(for prompt: String, now: Date = Date()) -> ModelReply? {
        guard prompt.count <= 300 else { return nil }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?!.")))
            .replacingOccurrences(of: "’", with: "'")
        if let parts = captures(weatherPattern, in: text) {
            let location = parts[1]
            let words = location.lowercased().split(separator: " ")
            let qualifiers: Set<Substring> = ["and", "or", "versus", "vs", "next", "last", "at", "with", "when", "near", "here", "there", "today", "tomorrow", "week", "yesterday", "please", "fahrenheit", "celsius"]
            if words.count <= 5, qualifiers.isDisjoint(with: words), parts[0].isEmpty || parts[2].isEmpty {
                let day = (parts[0].isEmpty ? parts[2] : parts[0]).lowercased()
                let request = WeatherRequest(location: location, dayOffset: day == "tomorrow" ? 1 : 0)
                return ModelReply(text: "Checking the forecast.", diagram: nil, weatherRequest: request)
            }
        }

        guard let parts = captures(statisticsPattern, in: text), let metrics = indicators[parts[1].lowercased()] else { return nil }
        let names = parts[0].lowercased().replacingOccurrences(of: #"\s+(?:and|vs\.?|versus)\s+"#, with: ",", options: .regularExpression)
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "^the ", with: "", options: .regularExpression) }
            .filter { !$0.isEmpty }
        let codes = names.compactMap { countries[$0] }
        guard (2...8).contains(codes.count), codes.count == names.count, Set(codes).count == codes.count else { return nil }

        var start = Int(parts[3]), end = start
        if let count = Int(parts[2]) {
            guard (1...50).contains(count) else { return nil }
            let year = Calendar(identifier: .gregorian).component(.year, from: now)
            start = year - count
            end = year - 1
        }
        let request = StatisticsRequest(question: prompt, countries: codes, indicators: metrics, startYear: start, endYear: end)
        guard (try? request.validated()) != nil else { return nil }
        return ModelReply(text: "Checking published data.", diagram: nil, statisticsRequest: request)
    }

    private static func captures(_ regex: NSRegularExpression, in text: String) -> [String]? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
