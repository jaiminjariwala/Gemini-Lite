import Foundation

public enum StatisticalChartKind: String, Codable, CaseIterable, Sendable { case bar, line, area, scatter, donut, treemap }
public struct StatisticsRequest: Codable, Equatable, Sendable {
    public var question: String
    public var countries: [String]
    public var indicators: [String]
    public var startYear: Int?
    public var endYear: Int?
    public var showChart: Bool?
    public init(question: String, countries: [String] = [], indicators: [String] = [], startYear: Int? = nil, endYear: Int? = nil, showChart: Bool? = nil) {
        self.question = question; self.countries = countries; self.indicators = indicators; self.startYear = startYear; self.endYear = endYear; self.showChart = showChart
    }
    public func validated() throws -> Self {
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        guard !question.isEmpty, question.count <= 3000, countries.count <= 8, indicators.count <= 4,
              countries.allSatisfy({ $0.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil }),
              indicators.allSatisfy({ StatisticsIndicator.find($0) != nil }),
              (startYear ?? 1960) >= 1960, (endYear ?? year) <= year + 5,
              (startYear ?? 1960) <= (endYear ?? year) else { throw StatisticsError.invalidData }
        return self
    }
}
public struct StatisticsIndicator: Sendable {
    public let id: String; public let title: String; public let unit: String
    public static let all: [Self] = [
        .init(id: "NY.GDP.MKTP.CD", title: "GDP", unit: "current US$"),
        .init(id: "NY.GDP.PCAP.CD", title: "GDP per capita", unit: "current US$ per person"),
        .init(id: "NY.GDP.MKTP.PP.CD", title: "GDP, purchasing power parity", unit: "current international $"),
        .init(id: "NY.GDP.PCAP.PP.CD", title: "GDP per capita, PPP", unit: "current international $ per person"),
        .init(id: "NY.GDP.MKTP.KD.ZG", title: "Real GDP growth", unit: "% annual change"),
        .init(id: "NY.GDP.MKTP.KD", title: "Real GDP", unit: "constant 2015 US$"),
        .init(id: "SP.POP.TOTL", title: "Population", unit: "people"),
        .init(id: "SP.DYN.LE00.IN", title: "Life expectancy at birth", unit: "years"),
        .init(id: "FP.CPI.TOTL.ZG", title: "Consumer price inflation", unit: "% annual change"),
        .init(id: "SL.UEM.TOTL.ZS", title: "Unemployment", unit: "% of labor force, modelled ILO estimate"),
        .init(id: "IT.NET.USER.ZS", title: "Internet use", unit: "% of population"),
        .init(id: "EG.FEC.RNEW.ZS", title: "Renewable energy consumption", unit: "% of total final energy"),
        .init(id: "SE.XPD.TOTL.GD.ZS", title: "Education expenditure", unit: "% of GDP"),
        .init(id: "SH.XPD.CHEX.GD.ZS", title: "Health expenditure", unit: "% of GDP"),
        .init(id: "MS.MIL.XPND.GD.ZS", title: "Military expenditure", unit: "% of GDP")
    ]
    public static func find(_ id: String) -> Self? { all.first { $0.id == id } }
}
public struct StatisticSource: Codable, Equatable, Identifiable, Sendable {
    public var id: String; public var title: String; public var url: String; public var updated: String?
    public var safeURL: URL? {
        guard let u = URL(string: url), u.scheme == "https", u.host != nil, u.user == nil, u.password == nil else { return nil }; return u
    }
    public init(id: String, title: String, url: String, updated: String? = nil) { self.id = id; self.title = title; self.url = url; self.updated = updated }
}
public struct StatisticalPoint: Codable, Equatable, Identifiable, Sendable {
    public var category: String; public var series: String; public var period: String
    public var value: Double; public var x: Double?; public var lower: Double?; public var upper: Double?
    public var sourceID: String; public var evidence: String?; public var status: String
    public var id: String { category + "|" + series + "|" + period }
    public init(category: String, series: String, period: String, value: Double, x: Double? = nil, lower: Double? = nil, upper: Double? = nil, sourceID: String, evidence: String? = nil, status: String = "reported") {
        self.category = category; self.series = series; self.period = period; self.value = value; self.x = x; self.lower = lower; self.upper = upper; self.sourceID = sourceID; self.evidence = evidence; self.status = status
    }
}
public struct StatisticalChart: Codable, Equatable, Identifiable, Sendable {
    public var id: String; public var title: String; public var unit: String; public var kind: StatisticalChartKind; public var points: [StatisticalPoint]
    public init(id: String, title: String, unit: String, kind: StatisticalChartKind = .bar, points: [StatisticalPoint]) { self.id = id; self.title = title; self.unit = unit; self.kind = kind; self.points = points }
    public var periods: [String] { Array(Set(points.map(\.period))).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    public var series: [String] { Array(Set(points.map(\.series))).sorted() }
    public func comparison(period: String?, included: Set<String>) -> [StatisticalPoint] {
        let filtered = points.filter { included.contains($0.series) }
        if let period { return filtered.filter { $0.period == period }.sorted { $0.value > $1.value } }
        // Latest for each series, retaining actual years rather than implying a common year.
        return series.compactMap { name in filtered.filter { $0.series == name }.max { $0.period.localizedStandardCompare($1.period) == .orderedAscending } }.sorted { $0.value > $1.value }
    }
}
public struct StatisticsSnapshot: Codable, Equatable, Sendable {
    public var title: String; public var summary: String; public var fetchedAt: Date; public var sources: [StatisticSource]; public var charts: [StatisticalChart]
    public var request: StatisticsRequest?; public var notes: String?
    public var searchSuggestionsHTML: String? = nil
    public init(title: String, summary: String, fetchedAt: Date = Date(), sources: [StatisticSource], charts: [StatisticalChart], request: StatisticsRequest? = nil, notes: String? = nil) { self.title = title; self.summary = summary; self.fetchedAt = fetchedAt; self.sources = sources; self.charts = charts; self.request = request; self.notes = notes }
    public func validated() throws -> Self {
        guard !title.isEmpty, title.count <= 250, summary.count <= 6000, (1...4).contains(charts.count), (1...40).contains(sources.count), Set(sources.map(\.id)).count == sources.count, sources.allSatisfy({ $0.safeURL != nil }), Set(charts.map(\.id)).count == charts.count else { throw StatisticsError.invalidData }
        let ids = Set(sources.map(\.id))
        for c in charts {
            guard !c.title.isEmpty, c.title.count <= 250, c.unit.count <= 160, (1...1000).contains(c.points.count), Set(c.points.map(\.id)).count == c.points.count else { throw StatisticsError.invalidData }
            for p in c.points {
                guard p.value.isFinite, p.x?.isFinite != false, p.lower?.isFinite != false, p.upper?.isFinite != false,
                      ids.contains(p.sourceID), !p.category.isEmpty, !p.series.isEmpty, !p.period.isEmpty,
                      p.category.count <= 160, p.series.count <= 160, p.period.count <= 80,
                      ["reported", "estimate", "forecast"].contains(p.status),
                      p.lower == nil || p.upper == nil || p.lower! <= p.upper! else { throw StatisticsError.invalidData }
            }
        }
        return self
    }
    public var csv: String {
        func cell(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var rows = ["Metric,Category,Series,Period,Value,Unit,Status,Source,Retrieved"]
        for c in charts { for p in c.points {
            rows.append([c.title, p.category, p.series, p.period, String(p.value), c.unit, p.status, sources.first { $0.id == p.sourceID }?.url ?? "", ISO8601DateFormatter().string(from: fetchedAt)].map(cell).joined(separator: ","))
        }}
        return rows.joined(separator: "\n")
    }
}
public enum StatisticsError: LocalizedError {
    case invalidData, unavailable, noObservations, groundingUnavailable, noGroundedData
    public var errorDescription: String? {
        switch self {
        case .invalidData: "The statistics could not be validated. No unverified chart was displayed."
        case .unavailable: "The statistics source is temporarily unavailable. Try refreshing shortly."
        case .noObservations: "No published observations were found for that selection. Try an earlier year or another indicator."
        case .groundingUnavailable: "Web-sourced statistics need a Gemini connection with Google Search grounding enabled."
        case .noGroundedData: "I couldn't find enough source-backed numeric data to build this chart. Try naming a metric, places, and period."
        }
    }
}

/// Stable, locale-independent short labels; exact observations remain in the table/CSV.
public enum StatisticsNumber {
    public static func compact(_ value: Double, fractionDigits: Int = 1) -> String {
        guard value.isFinite else { return "—" }
        let magnitude = abs(value)
        let scale: (Double, String) = magnitude >= 1e12 ? (1e12, "T") : magnitude >= 1e9 ? (1e9, "B") : magnitude >= 1e6 ? (1e6, "M") : magnitude >= 1e3 ? (1e3, "K") : (1, "")
        let scaled = value / scale.0
        return scaled.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...fractionDigits))) + scale.1
    }
}
