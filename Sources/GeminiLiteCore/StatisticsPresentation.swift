import Foundation

public enum StatisticsPresentation {
    public static func allowedKinds(for chart: StatisticalChart) -> [StatisticalChartKind] {
        var kinds: [StatisticalChartKind] = [.bar]
        let histories = Dictionary(grouping: chart.points, by: \.series)
        let hasTrend = histories.values.contains { Set($0.map(\.period)).count > 1 }
        if hasTrend { kinds.append(.line) }
        if hasTrend && histories.values.allSatisfy({ Set($0.map(\.period)).count > 1 }) {
            kinds.append(.area)
        }
        if chart.points.count > 1 && chart.points.allSatisfy({ $0.x != nil }) { kinds.append(.scatter) }
        if chart.series.count > 1 && chart.points.allSatisfy({ $0.value >= 0 }) {
            if !isPercentage(chart.unit) && !chart.unit.contains("years") { kinds.append(.treemap) }
            if chart.kind == .donut { kinds.append(.donut) }
        }
        return kinds
    }

    public static func preferredKind(for chart: StatisticalChart, request: StatisticsRequest?) -> StatisticalChartKind {
        let choices = allowedKinds(for: chart)
        let question = request?.question ?? ""
        for (kind, pattern) in [
            (StatisticalChartKind.line, #"\bline (chart|graph)\b"#),
            (.bar, #"\bbar (chart|graph)\b"#),
            (.area, #"\barea chart\b"#),
            (.scatter, #"\bscatter( ?plot| chart)\b"#),
            (.donut, #"\b(donut|doughnut|pie) chart\b"#),
            (.treemap, #"\b(tree ?map)\b"#)
        ] where choices.contains(kind) && matches(pattern, in: question) {
            return kind
        }
        if choices.contains(.scatter) && chart.kind == .scatter { return .scatter }
        if choices.contains(.line) {
            let explicitTrend = matches(#"\b(over time|trend|since|evolv\w*|has .{0,60} changed|cooled|growth over|year[- ]by[- ]year|over the (last|past)|last \d+ years|past \d+ years)\b"#, in: question)
            let dateWindow = request?.startYear.flatMap { start in request?.endYear.map { $0 > start } } ?? false
            let latestOnly = matches(#"\b(latest|right now|as of)\b"#, in: question)
            if explicitTrend || (!latestOnly && (dateWindow || chart.kind == .line || chart.kind == .area)) {
                return chart.kind == .area && choices.contains(.area) ? .area : .line
            }
        }
        if [.donut, .treemap].contains(chart.kind) && choices.contains(chart.kind) { return chart.kind }
        return .bar
    }

    public static func shouldShowChart(_ chart: StatisticalChart, request: StatisticsRequest?) -> Bool {
        let question = request?.question ?? ""
        if request?.showChart == false || matches(#"\b(no (charts?|graphs?)|text only|just (the number|tell me))\b"#, in: question) { return false }
        if request?.showChart == true || matches(#"\b(chart|graph|plot|treemap)\b"#, in: question) { return true }
        let kind = preferredKind(for: chart, request: request)
        return kind == .line || kind == .area || kind == .scatter || chart.series.count > 1
    }

    public static func usesHorizontalBars(_ points: [StatisticalPoint]) -> Bool {
        points.count >= 5 || points.contains { $0.series.count >= 23 }
    }

    public static func barHoverAddsContext(_ point: StatisticalPoint, among points: [StatisticalPoint]) -> Bool {
        point.status != "reported" || point.lower != nil || point.upper != nil ||
            points.contains { $0.period != point.period || $0.sourceID != point.sourceID } ||
            needsMoreBarPrecision(point, among: points)
    }

    public static func barHoverValue(_ point: StatisticalPoint, unit: String, among points: [StatisticalPoint]) -> String {
        let digits = needsMoreBarPrecision(point, among: points) ? 2 : 1
        let number = StatisticsNumber.compact(point.value, fractionDigits: digits)
        return isPercentage(unit) ? number + unit.trimmingCharacters(in: .whitespaces) : number + " " + unit
    }

    private static func needsMoreBarPrecision(_ point: StatisticalPoint, among points: [StatisticalPoint]) -> Bool {
        let label = StatisticsNumber.compact(point.value)
        let preciseLabel = StatisticsNumber.compact(point.value, fractionDigits: 2)
        return points.contains { other in
            other.id != point.id && StatisticsNumber.compact(other.value) == label &&
                StatisticsNumber.compact(other.value, fractionDigits: 2) != preciseLabel
        }
    }

    public static func valueLabel(_ value: Double, unit: String) -> String {
        let number = StatisticsNumber.compact(value)
        return isPercentage(unit) ? number + "%" : number + " " + unit
    }

    public static func insight(for chart: StatisticalChart, points: [StatisticalPoint], kind: StatisticalChartKind) -> String? {
        guard let first = points.first else { return nil }
        if points.count == 1 {
            let qualifier = first.status == "reported" ? "" : " (\(first.status))"
            return "\(first.series) · \(first.period)\(qualifier) — \(chart.title): \(valueLabel(first.value, unit: chart.unit))."
        }
        if kind == .line || kind == .area {
            let series = Dictionary(grouping: points, by: \.series)
            if chart.id == "FP.CPI.TOTL.ZG" {
                let changes = series.keys.sorted().compactMap { name -> (name: String, drop: Double, peak: String, latest: String)? in
                    guard let history = series[name], let latest = history.last,
                          let peak = history.max(by: { $0.value < $1.value }),
                          peak.period != latest.period, peak.value > latest.value else { return nil }
                    return (name, peak.value - latest.value, peak.period, latest.period)
                }.sorted { $0.drop > $1.drop }
                if let largest = changes.first {
                    let count = changes.count == series.count ? "Inflation was below its peak in every displayed country." :
                        "Inflation was below its peak in \(changes.count) of \(series.count) displayed countries."
                    return count + " \(largest.name) had the largest drop, down \(StatisticsNumber.compact(largest.drop)) percentage points from \(largest.peak) to \(largest.latest)."
                }
            }
            let commonPeriods = series.values.map { Set($0.map(\.period)) }.reduce(Set(points.map(\.period))) { $0.intersection($1) }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            if let start = commonPeriods.first, let end = commonPeriods.last, start != end {
                let changes = series.keys.sorted().compactMap { name -> (name: String, from: Double, to: Double)? in
                    guard let history = series[name], let from = history.first(where: { $0.period == start })?.value,
                          let to = history.first(where: { $0.period == end })?.value else { return nil }
                    return (name, from, to)
                }
                let ordered = changes.sorted { abs($0.to - $0.from) > abs($1.to - $1.from) }
                let notable = ordered.prefix(series.count <= 3 ? 3 : 2).map { row in
                    let difference = row.to - row.from
                    if difference == 0 { return "\(row.name) was unchanged." }
                    let direction = difference > 0 ? "rose" : "fell"
                    let magnitude = abs(difference)
                    let relative = magnitude / row.from
                    let change: String
                    if isPercentage(chart.unit) {
                        change = StatisticsNumber.compact(magnitude) + " percentage points"
                    } else if row.from > 0 && relative.isFinite {
                        change = relative.formatted(.percent.precision(.fractionLength(0...1)))
                    } else {
                        change = valueLabel(magnitude, unit: chart.unit)
                    }
                    return "\(row.name) \(direction) \(change)."
                }
                if !notable.isEmpty {
                    let scope = series.count > 3 ? "Largest changes, \(start)–\(end)" : "\(start)–\(end)"
                    return scope + " · " + notable.joined(separator: " ")
                }
            }
            return "Coverage differs across the selected series. Use the point dates to compare observations that share a period."
        }
        guard kind != .scatter else { return nil }
        let ranked = points.sorted { $0.value > $1.value }
        guard let highest = ranked.first, let lowest = ranked.last else { return nil }
        if highest.value == lowest.value { return "All \(points.count) displayed values are equal at \(valueLabel(highest.value, unit: chart.unit))." }
        if Set(points.map(\.period)).count > 1 {
            return "\(highest.series) has the highest displayed value (\(highest.period)). Observation years differ, so use the period picker for a same-year comparison."
        }
        if kind == .treemap || kind == .donut {
            let total = points.reduce(0) { $0 + $1.value }
            if total > 0 && total.isFinite {
                let share = (highest.value / total).formatted(.percent.precision(.fractionLength(0...1)))
                return "\(highest.series) accounts for \(share) of the displayed total."
            }
        }
        let gap = highest.value - lowest.value
        guard gap.isFinite else { return nil }
        let gapLabel = isPercentage(chart.unit) ? StatisticsNumber.compact(gap) + " percentage points" : valueLabel(gap, unit: chart.unit)
        return "The gap between \(highest.series) and \(lowest.series) is \(gapLabel) in \(highest.period)."
    }

    private static func isPercentage(_ unit: String) -> Bool {
        unit.trimmingCharacters(in: .whitespaces).hasPrefix("%")
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
