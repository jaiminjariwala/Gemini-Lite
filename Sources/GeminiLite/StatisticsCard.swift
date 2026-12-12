import SwiftUI
import Charts
import AppKit
import UniformTypeIdentifiers
import GeminiLiteCore

/// Native, data-backed charts. Colors, typography and controls follow Google's
/// quiet blue-led palette and DeepMind's restrained scientific presentation.
struct StatisticsCard: View {
    let snapshot: StatisticsSnapshot
    var animateEntry = true
    @State private var hasPresented = false
    var refreshing = false
    var refreshError: String?
    var onRefresh: () -> Void = {}
    var onAsk: (String) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animationStart: Date?
    @State private var metricID = ""
    @State private var selectedKind: StatisticalChartKind?
    @State private var period = ""
    @State private var hidden: Set<String> = []
    @State private var hovered: StatisticalPoint?
    @State private var hoverLocation = CGPoint.zero
    @State private var showTable = false
    @State private var showChartText = false
    @State private var showSources = false
    @State private var suggestionsHeight: CGFloat = 90
    @State private var exportError: String?
    private let colors: [Color] = [Color(red: 0.26, green: 0.52, blue: 0.96), Color(red: 0.20, green: 0.66, blue: 0.33), Color(red: 0.63, green: 0.26, blue: 0.96), Color(red: 0.98, green: 0.65, blue: 0.12), Color(red: 0.92, green: 0.26, blue: 0.21), Color(red: 0.0, green: 0.60, blue: 0.65), Color(red: 0.86, green: 0.31, blue: 0.65), Color(red: 0.45, green: 0.49, blue: 0.55)]
    private var chart: StatisticalChart { snapshot.charts.first { $0.id == metricID } ?? snapshot.charts[0] }
    private var included: Set<String> { Set(chart.series).subtracting(hidden) }
    private var displayed: [StatisticalPoint] {
        let included = self.included
        let kind = self.kind
        let isTrend = kind == .line || kind == .area
        if kind == .bar || kind == .donut || kind == .treemap { return chart.comparison(period: period.isEmpty ? nil : period, included: included) }
        return chart.points.filter { included.contains($0.series) && (isTrend || period.isEmpty || $0.period <= period) }
            .sorted { $0.period == $1.period ? $0.series < $1.series : $0.period.localizedStandardCompare($1.period) == .orderedAscending }
    }
    private var isTrend: Bool { kind == .line || kind == .area }
    private var kind: StatisticalChartKind {
        selectedKind ?? StatisticsPresentation.preferredKind(for: chart, request: snapshot.request)
    }
    private var showsChart: Bool { StatisticsPresentation.shouldShowChart(chart, request: snapshot.request) }
    private var horizontalBars: Bool { kind == .bar && StatisticsPresentation.usesHorizontalBars(displayed) }
    private var chartHeight: CGFloat {
        if horizontalBars { return max(290, CGFloat(displayed.count) * 34 + 35) }
        return kind == .donut ? 265 : 290
    }
    private var periodLabel: String {
        if isTrend, let first = displayed.first, let last = displayed.last { return first.period + "–" + last.period }
        if !period.isEmpty { return period }
        let periods = Set(displayed.map(\.period))
        return periods.count > 1 ? "Latest published · mixed periods" : periods.first ?? "Latest published"
    }
    private var allowedKinds: [StatisticalChartKind] { StatisticsPresentation.allowedKinds(for: chart) }
    private var trendTicks: [String] {
        let periods = Set(displayed.map(\.period)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard periods.count > 7 else { return periods }
        return (0...5).map { periods[$0 * (periods.count - 1) / 5] }
    }
    private func name(_ kind: StatisticalChartKind) -> String { kind.rawValue.capitalized }
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(alignment: .top, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack { metricPicker; if showsChart { chartPicker }; if !isTrend && chart.periods.count > 1 { yearPicker } }
                    VStack(alignment: .leading, spacing: 8) { metricPicker; if showsChart { chartPicker }; if !isTrend && chart.periods.count > 1 { yearPicker } }
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Refresh data", action: onRefresh).disabled(refreshing)
                    Button(showTable ? "Hide exact data" : "Show exact data") { showTable.toggle() }
                    Button(showSources ? "Hide sources and notes" : "Sources and notes") { showSources.toggle() }
                    Button("Select chart text…") { showChartText = true }
                    Button("Copy chart text") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(chartText, forType: .string)
                    }
                    Button("Export CSV", action: exportCSV)
                } label: { Image(systemName: "ellipsis").font(.system(size: 15)).frame(width: 24, height: 24) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Chart details")
                if refreshing { ProgressView().controlSize(.small) }
            }
            Text(chart.unit + " · " + periodLabel)
                .font(.ui(size: 11)).foregroundStyle(Design.muted)
            if displayed.isEmpty {
                ContentUnavailableView("No observations", systemImage: "chart.xyaxis.line", description: Text("No published values for this year and selection. Try another year."))
                    .frame(height: 270)
            } else {
                if showsChart {
                    if kind == .line || kind == .area || kind == .scatter { legend }
                    if kind == .treemap {
                        treemap.frame(height: 300)
                    } else {
                        TimelineView(.animation(paused: animationStart == nil || reduceMotion)) { context in
                            plot(elapsed: animationStart.map { context.date.timeIntervalSince($0) } ?? .infinity)
                        }
                        .frame(height: chartHeight)
                    }
                }
                if let takeaway = StatisticsPresentation.insight(for: chart, points: displayed, kind: kind) {
                    Text(takeaway)
                        .font(.ui(size: 13))
                        .foregroundStyle(Design.text)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                } else if !snapshot.summary.isEmpty {
                    Text(snapshot.summary).font(.ui(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
                if (kind == .treemap || kind == .donut) && showsChart {
                    Text("Shares are calculated from the displayed values.").font(.ui(size: 11)).foregroundStyle(Design.muted)
                }
            }
            if showTable { dataTable }
            if let html = snapshot.searchSuggestionsHTML { SearchSuggestions(html: html, height: $suggestionsHeight).frame(height: suggestionsHeight) }
            if showSources {
            VStack(alignment: .leading, spacing: 7) {
                if let notes = snapshot.notes { Text(notes).font(.ui(size: 11)).foregroundStyle(Design.muted).textSelection(.enabled) }
                ForEach(snapshot.sources) { source in
                    if let url = source.safeURL {
                        Link(destination: url) { HStack(alignment: .firstTextBaseline, spacing: 5) { Image(systemName: "link"); Text(source.title).lineLimit(2); if let updated = source.updated { Text("· updated \(updated)").foregroundStyle(Design.muted) } }.font(.ui(size: 11)) }
                    }
                }
                Text("Retrieved \(snapshot.fetchedAt.formatted(date: .abbreviated, time: .shortened))").font(.ui(size: 11)).foregroundStyle(Design.muted)
            }
            }
            if let message = refreshError ?? exportError { Text(message + " Your last successful data is still shown.").font(.ui(size: 12)).foregroundStyle(Design.muted) }
        }
        .textSelection(.enabled)
        .foregroundStyle(Design.text).padding(.vertical, 12)
        .sheet(isPresented: $showChartText) {
            VStack(alignment: .trailing) {
                SelectableChartTranscript(text: chartText)
                Button("Done") { showChartText = false }.keyboardShortcut(.cancelAction)
            }.padding().frame(minWidth: 440, minHeight: 320)
        }
        .task(id: AnimationKey(metric: chart.id, kind: kind, period: period, fetchedAt: snapshot.fetchedAt, reduceMotion: reduceMotion)) {
            let shouldAnimate = hasPresented || animateEntry
            hasPresented = true
            animationStart = nil
            guard shouldAnimate, showsChart, !reduceMotion, kind == .bar || isTrend, !displayed.isEmpty else { return }
            animationStart = .now
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { animationStart = nil }
        }
        .onChange(of: metricID) { _, _ in selectMetric() }
        .onChange(of: snapshot.fetchedAt) { _, _ in
            if !chart.periods.contains(period) { period = "" }
            if let selectedKind, !allowedKinds.contains(selectedKind) { self.selectedKind = nil }
            hidden.formIntersection(chart.series)
            if hidden.count == chart.series.count { hidden = [] }
            hovered = nil
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Interactive statistics: \(snapshot.title)")
    }
    @ViewBuilder private func menuLabel(_ label: String) -> some View {
        let pill = HStack(spacing: 8) {
            Text(label).font(.ui(size: 13, weight: .medium)).lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(Design.text)
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .contentShape(Capsule())

        if #available(macOS 26.0, *) {
            pill.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            pill
                .background(.regularMaterial, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Design.border, lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
    }
    private func chartMenu(_ label: String, field: String, items: [ChartMenuItem]) -> some View {
        menuLabel(label)
            .accessibilityHidden(true)
            .overlay {
                ChartMenuTrigger(label: field + ", " + label, items: items)
            }
            .fixedSize()
            .help(field)
    }

    private var metricPicker: some View {
        chartMenu(chart.title, field: "Metric", items: snapshot.charts.map { candidate in
            ChartMenuItem(title: candidate.title, selected: candidate.id == chart.id) {
                metricID = candidate.id
            }
        })
    }

    private var chartPicker: some View {
        chartMenu(name(kind), field: "Chart type", items: allowedKinds.map { candidate in
            ChartMenuItem(title: name(candidate), selected: candidate == kind) {
                selectedKind = candidate
                hovered = nil
            }
        })
    }

    private var yearPicker: some View {
        let items = ([""] + chart.periods.reversed()).map { year in
            ChartMenuItem(title: year.isEmpty ? "Latest available" : year, selected: period == year) {
                period = year
                hovered = nil
            }
        }
        return chartMenu(period.isEmpty ? "Latest available" : period, field: "Observation period", items: items)
    }
    private func selectMetric() {
        selectedKind = nil; period = ""; hidden = []; hovered = nil
    }
    private let markerSize: CGFloat = 11
    private let markerSymbols = [
        "circle.fill", "star.fill", "diamond.fill", "sun.max.fill",
        "moon.fill", "square.fill", "triangle.fill", "hexagon.fill"
    ]

    private func seriesMarker(_ series: String, size: CGFloat, domain: [String]? = nil) -> some View {
        let index = (domain ?? chart.series).firstIndex(of: series) ?? 0
        return Image(systemName: markerSymbols[index % markerSymbols.count])
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(colors[index % colors.count])
            .frame(width: size + 2, height: size + 2)
            .accessibilityHidden(true)
    }

    private var legend: some View {
        let series = chart.series
        let columns = min(3, max(1, series.count))
        let rows = (series.count + columns - 1) / columns
        let columnOrder = (0..<rows).flatMap { row in
            (0..<columns).map { column in column * rows + row }
        }

        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: columns),
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(columnOrder, id: \.self) { index in
                if series.indices.contains(index) {
                    legendButton(series[index])
                } else {
                    Color.clear.frame(height: 0)
                }
            }
        }
    }

    private func legendButton(_ series: String) -> some View {
        Button {
            if hidden.contains(series) { hidden.remove(series) }
            else if included.count > 1 { hidden.insert(series) }
            hovered = nil
        } label: {
            HStack(spacing: 6) {
                if kind == .area {
                    let index = chart.series.firstIndex(of: series) ?? 0
                    Circle().fill(colors[index % colors.count]).frame(width: 8, height: 8)
                } else {
                    seriesMarker(series, size: markerSize)
                }
                Text(series).font(.ui(size: 12)).lineLimit(2)
            }
                .foregroundStyle(Design.text).opacity(hidden.contains(series) ? 0.35 : 1)
        }.buttonStyle(.plain).accessibilityLabel("\(series), \(hidden.contains(series) ? "hidden" : "shown")")
    }

    private struct AnimationKey: Equatable {
        let metric: String
        let kind: StatisticalChartKind
        let period: String
        let fetchedAt: Date
        let reduceMotion: Bool
    }

    private let rankingLabelWidth: CGFloat = 113

    private func barLabel(_ value: Double, progress: Double) -> some View {
        Text(StatisticsNumber.compact(value))
            .textSelection(.enabled)
            .font(.ui(size: 14, weight: .medium)).monospacedDigit()
            .foregroundStyle(Design.text).opacity(progress > 0 ? 1 : 0)
    }

    private func plot(elapsed: TimeInterval) -> some View {
        let points = displayed
        let kind = self.kind
        let horizontalBars = kind == .bar && StatisticsPresentation.usesHorizontalBars(points)
        let trendMarkerSize: CGFloat = points.count > 45 ? 6 : markerSize
        let series = chart.series
        let trendProgress = isTrend ? min(1, max(0, elapsed / 0.85)) : 1
        let barDelay = min(0.22, 0.62 / Double(max(1, points.count - 1)))

        return Chart {
            ForEach(Array(points.enumerated()), id: \.element.id) { index, p in
                let barProgress = kind == .bar ? min(1, max(0, (elapsed - Double(index) * barDelay) / 0.55)) : 1
                switch kind {
                case .bar:
                    let eased = 1 - pow(1 - barProgress, 3)
                    let value = p.value * eased
                    if horizontalBars {
                        RuleMark(x: .value(chart.unit, p.value)).opacity(0)
                        BarMark(x: .value(chart.unit, value), y: .value("Series", p.series)).cornerRadius(4)
                            .annotation(position: p.value < 0 ? .leading : .trailing) {
                                barLabel(value, progress: barProgress)
                            }
                            .foregroundStyle(by: .value("Series", p.series))
                    } else {
                        RuleMark(y: .value(chart.unit, p.value)).opacity(0)
                        BarMark(x: .value("Series", p.series), y: .value(chart.unit, value)).cornerRadius(4)
                            .annotation(position: p.value < 0 ? .bottom : .top) { barLabel(value, progress: barProgress) }
                            .foregroundStyle(by: .value("Series", p.series))
                    }
                case .line:
                    LineMark(x: .value("Period", p.period), y: .value(chart.unit, p.value), series: .value("Series", p.series))
                        .foregroundStyle(by: .value("Series", p.series))
                        .lineStyle(StrokeStyle(lineWidth: 2.5)).opacity(trendProgress == 1 ? 1 : 0)
                    PointMark(x: .value("Period", p.period), y: .value(chart.unit, p.value))
                        .symbol { seriesMarker(p.series, size: hovered?.id == p.id ? markerSize + 2 : trendMarkerSize, domain: series) }
                        .opacity(trendProgress == 1 ? 1 : 0)
                case .area:
                    AreaMark(x: .value("Period", p.period), y: .value(chart.unit, p.value), stacking: .unstacked)
                        .foregroundStyle(by: .value("Series", p.series)).opacity(trendProgress == 1 ? 0.14 : 0)
                    LineMark(x: .value("Period", p.period), y: .value(chart.unit, p.value), series: .value("Series", p.series))
                        .foregroundStyle(by: .value("Series", p.series))
                        .lineStyle(StrokeStyle(lineWidth: 2.5)).opacity(trendProgress == 1 ? 1 : 0)
                case .scatter:
                    PointMark(x: .value("X", p.x ?? 0), y: .value(chart.unit, p.value))
                        .symbol { seriesMarker(p.series, size: hovered?.id == p.id ? markerSize + 2 : markerSize, domain: series) }
                case .treemap:
                    PointMark(x: .value("Series", p.series), y: .value(chart.unit, p.value)).opacity(0)
                case .donut:
                    SectorMark(angle: .value(chart.unit, p.value), innerRadius: .ratio(0.65), angularInset: 2).cornerRadius(4).foregroundStyle(by: .value("Series", p.series))
                }
                if let lower = p.lower, let upper = p.upper, kind == .bar {
                    if horizontalBars {
                        RuleMark(xStart: .value("Lower", lower), xEnd: .value("Upper", upper), y: .value("Series", p.series))
                            .foregroundStyle(Design.text).opacity(barProgress == 1 ? 1 : 0)
                    } else {
                        RuleMark(x: .value("Series", p.series), yStart: .value("Lower", lower), yEnd: .value("Upper", upper))
                            .foregroundStyle(Design.text).opacity(barProgress == 1 ? 1 : 0)
                    }
                }
            }
        }
        .chartForegroundStyleScale(domain: series, range: series.indices.map { colors[$0 % colors.count] })
        .chartLegend(.hidden)
        .chartXAxis {
            if isTrend {
                AxisMarks(values: trendTicks) { value in
                    AxisValueLabel {
                        if let label = value.as(String.self) {
                            Text(label).textSelection(.enabled).font(.ui(size: 14, weight: .medium)).foregroundStyle(Design.text)
                        }
                    }
                    AxisTick().foregroundStyle(Design.border)
                }
            } else {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    if horizontalBars { AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Design.border) }
                    AxisValueLabel {
                        if let label = value.as(String.self) {
                            Text(label).textSelection(.enabled)
                        } else if let number = value.as(Double.self) {
                            Text(StatisticsNumber.compact(number)).textSelection(.enabled)
                        }
                    }.font(.ui(size: 14, weight: .medium)).foregroundStyle(Design.text)
                    AxisTick().foregroundStyle(Design.border)
                }
            }
        }
        .chartYAxis {
            if horizontalBars {
                AxisMarks(preset: .aligned, position: .leading, values: points.map(\.series)) { value in
                    AxisValueLabel(centered: true, anchor: .trailing, offsetsMarks: true, orientation: .horizontal, horizontalSpacing: 8) {
                        if let label = value.as(String.self) {
                            Text(label).lineLimit(2).frame(width: rankingLabelWidth, alignment: .trailing)
                                .font(.ui(size: 12, weight: .medium)).foregroundStyle(.clear).accessibilityHidden(true)
                        }
                    }
                }
            } else {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Design.border)
                    AxisValueLabel {
                        if let n = value.as(Double.self) {
                            Text(StatisticsNumber.compact(n)).textSelection(.enabled)
                                .font(.ui(size: 14, weight: .medium)).foregroundStyle(Design.text)
                        }
                    }
                }
            }
        }
        .chartOverlay { proxy in GeometryReader { geometry in
            if trendProgress < 1, let frame = proxy.plotFrame {
                trendReveal(points: points, progress: trendProgress, proxy: proxy, bounds: geometry[frame])
            } else if kind != .bar || (elapsed >= 1.15 && points.contains(where: {
                StatisticsPresentation.barHoverAddsContext($0, among: points)
            })) { ZStack(alignment: .topLeading) {
                Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                    switch phase {
                    case .ended: hovered = nil
                    case .active(let location):
                        guard let frame = proxy.plotFrame else { hovered = nil; return }
                        let bounds = geometry[frame]
                        guard bounds.contains(location) else { hovered = nil; return }
                        let local = CGPoint(x: location.x - bounds.minX, y: location.y - bounds.minY)
                        if kind == .bar {
                            hovered = contextualBar(at: local, proxy: proxy, points: points)
                        } else if kind == .donut {
                            let dx = local.x - bounds.width / 2, dy = local.y - bounds.height / 2
                            let radius = min(bounds.width, bounds.height) / 2
                            let distance = hypot(dx, dy)
                            guard distance >= radius * 0.65, distance <= radius else { hovered = nil; return }
                            var angle = atan2(dx, -dy)
                            if angle < 0 { angle += .pi * 2 }
                            let target = angle / (.pi * 2) * displayed.reduce(0) { $0 + $1.value }
                            var total = 0.0
                            hovered = displayed.first { total += $0.value; return target <= total }
                        } else {
                            var nearest: StatisticalPoint?
                            var markerLocation = CGPoint.zero
                            var best = kind == .area ? CGFloat(45) : markerSize
                            for point in points {
                                let x: CGFloat? = kind == .scatter ? proxy.position(forX: point.x ?? 0) : proxy.position(forX: point.period)
                                if let x, let y = proxy.position(forY: point.value) {
                                    let distance = hypot(x - local.x, y - local.y)
                                    if distance < best {
                                        best = distance
                                        nearest = point
                                        markerLocation = CGPoint(x: bounds.minX + x, y: bounds.minY + y)
                                    }
                                }
                            }
                            hovered = nearest
                            hoverLocation = markerLocation
                            return
                        }
                        hoverLocation = location
                    }
                }
                hoverTooltip(in: geometry.size)
            } }
            if horizontalBars, let frame = proxy.plotFrame {
                let bounds = geometry[frame]
                ForEach(points) { point in
                    if let y = proxy.position(forY: point.series) {
                        Text(point.series)
                            .lineLimit(2)
                            .frame(width: rankingLabelWidth, alignment: .trailing)
                            .font(.ui(size: 12, weight: .medium))
                            .foregroundStyle(Design.text)
                            .textSelection(.enabled)
                            .position(x: bounds.minX - rankingLabelWidth / 2 - 8, y: bounds.minY + y)
                    }
                }
            }
        }}
        .accessibilityLabel("\(chart.title), \(displayed.count) observations in \(chart.unit). Exact values are available in View data.")
    }
    private func contextualBar(at location: CGPoint, proxy: ChartProxy, points: [StatisticalPoint]) -> StatisticalPoint? {
        let name: String? = horizontalBars ? proxy.value(atY: location.y) : proxy.value(atX: location.x)
        guard let point = points.first(where: { $0.series == name }),
              StatisticsPresentation.barHoverAddsContext(point, among: points) else { return nil }
        let coordinate = horizontalBars ? location.x : location.y
        let end = horizontalBars ? proxy.position(forX: point.value) : proxy.position(forY: point.value)
        let baseline = horizontalBars ? proxy.position(forX: 0.0) : proxy.position(forY: 0.0)
        guard let end, let baseline, coordinate >= min(end, baseline) - 3,
              coordinate <= max(end, baseline) + 3 else { return nil }
        return point
    }

    private func trendReveal(points: [StatisticalPoint], progress: Double, proxy: ChartProxy, bounds: CGRect) -> some View {
        let grouped = Dictionary(grouping: points, by: \.series)
        let colorDomain = chart.series
        let baseline = bounds.minY + (proxy.position(forY: 0.0) ?? bounds.height)
        let revealWidth = bounds.width * progress

        return Canvas { context, size in
            var clipped = context
            clipped.clip(to: Path(CGRect(x: 0, y: 0, width: bounds.minX + revealWidth, height: size.height)))
            for (index, series) in colorDomain.enumerated() {
                let positions = (grouped[series] ?? []).compactMap { point -> CGPoint? in
                    guard let x = proxy.position(forX: point.period), let y = proxy.position(forY: point.value) else { return nil }
                    return CGPoint(x: bounds.minX + x, y: bounds.minY + y)
                }
                guard let first = positions.first, let last = positions.last else { continue }
                let color = colors[index % colors.count]
                let line = Path { path in
                    path.move(to: first)
                    path.addLines(positions)
                }
                if kind == .area {
                    var area = line
                    area.addLine(to: CGPoint(x: last.x, y: baseline))
                    area.addLine(to: CGPoint(x: first.x, y: baseline))
                    area.closeSubpath()
                    clipped.fill(area, with: .color(color.opacity(0.14)))
                }
                clipped.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.5))
                if kind == .line {
                    let marker = context.resolveSymbol(id: series)
                    for position in positions where position.x <= bounds.minX + revealWidth {
                        if let marker { context.draw(marker, at: position) }
                    }
                }
            }
        } symbols: {
            if kind == .line {
                ForEach(colorDomain, id: \.self) { series in
                    seriesMarker(series, size: points.count > 45 ? 6 : markerSize).tag(series)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var treemap: some View {
        GeometryReader { geometry in
            let tiles = StatisticalTreemap.layout(displayed, width: geometry.size.width, height: geometry.size.height)
            let total = displayed.reduce(0) { $0 + max(0, $1.value) }
            ZStack(alignment: .topLeading) {
                ForEach(tiles, id: \.point.id) { tile in
                    let index = chart.series.firstIndex(of: tile.point.series) ?? 0
                    let share = (tile.point.value / total).formatted(.percent.precision(.fractionLength(1)))
                    RoundedRectangle(cornerRadius: 10)
                        .fill(colors[index % colors.count].opacity(0.22))
                        .overlay(alignment: .topLeading) {
                            ViewThatFits(in: [.horizontal, .vertical]) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tile.point.series).bold()
                                    Text(share)
                                }.fixedSize()
                                HStack(spacing: 6) { Text(tile.point.series).bold(); Text(share) }.fixedSize()
                                Text(share).fixedSize()
                                Color.clear.frame(width: 0, height: 0)
                            }
                            .font(.ui(size: 13)).padding(6)
                        }
                        .frame(width: max(0, tile.width - 4), height: max(0, tile.height - 4))
                        .clipped().offset(x: tile.x, y: tile.y)
                        .accessibilityLabel("\(tile.point.series), \(tile.point.value) \(chart.unit), \(tile.point.period)")
                }
                hoverTooltip(in: geometry.size)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .ended: hovered = nil
                case .active(let location):
                    hovered = tiles.first { CGRect(x: $0.x, y: $0.y, width: max(0, $0.width - 4), height: max(0, $0.height - 4)).contains(location) }?.point
                    hoverLocation = location
                }
            }
            .onDisappear { hovered = nil }
        }
    }
    @ViewBuilder private func hoverTooltip(in size: CGSize) -> some View {
        if let point = hovered {
            let location = hoverLocation
            let value = kind == .bar
                ? StatisticsPresentation.barHoverValue(point, unit: chart.unit, among: displayed)
                : StatisticsPresentation.valueLabel(point.value, unit: chart.unit)
            Color.clear.frame(width: size.width, height: size.height).overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(point.series).font(.ui(size: 13, weight: .semibold))
                    Text(value)
                        .font(.ui(size: 12)).monospacedDigit()
                    Text(point.period + (point.status == "reported" ? "" : " · " + point.status.capitalized)).font(.ui(size: 11)).opacity(0.8)
                    if let lower = point.lower, let upper = point.upper {
                        Text("Range: \(StatisticsNumber.compact(lower))–\(StatisticsNumber.compact(upper))").font(.ui(size: 11))
                    }
                    if kind == .bar, Set(displayed.map(\.sourceID)).count > 1,
                       let source = snapshot.sources.first(where: { $0.id == point.sourceID }) {
                        Text(source.title).font(.ui(size: 11)).opacity(0.8)
                    }
                }
                .foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 7)
                .fixedSize(horizontal: true, vertical: true)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 8))
                .alignmentGuide(.leading) { d in
                    -max(0, min(location.x + 10, size.width - d.width))
                }
                .alignmentGuide(.top) { d in
                    -max(0, min(location.y > d.height + 10 ? location.y - d.height - 8 : location.y + 10, size.height - d.height))
                }
            }.allowsHitTesting(false).transition(.opacity)
            .animation(.easeOut(duration: 0.12), value: hovered?.id)
            .accessibilityLabel("\(point.series), \(value), \(point.period)")
        }
    }
    private var dataTable: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("Series / period"); Spacer(); Text(chart.unit) }.font(.ui(size: 11, weight: .medium)).foregroundStyle(Design.muted)
            ForEach(displayed.suffix(60).reversed()) { point in
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Text("\(point.series) · \(point.period)"); Spacer(); Text(point.value.formatted(.number.precision(.significantDigits(3...10)))).monospacedDigit() }.font(.ui(size: 12))
                    if let source = snapshot.sources.first(where: { $0.id == point.sourceID }), let url = source.safeURL { Link("\(source.title) · \(point.status)", destination: url).font(.ui(size: 11)) }
                }.textSelection(.enabled)
            }
            if displayed.count > 60 { Text("Showing the last 60 observations. Export CSV for the complete dataset.").font(.ui(size: 11)).foregroundStyle(Design.muted) }
        }
    }
    private var chartText: String {
        ([chart.title, chart.unit + " · " + periodLabel] + displayed.map {
            [$0.series, $0.period, StatisticsNumber.compact($0.value), $0.value.formatted(), $0.status].joined(separator: "\t")
        }).joined(separator: "\n")
    }
    private func exportCSV() {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.commaSeparatedText]; panel.nameFieldStringValue = "statistics.csv"
        if panel.runModal() == .OK, let url = panel.url { do { try snapshot.csv.write(to: url, atomically: true, encoding: .utf8); exportError = nil } catch { exportError = error.localizedDescription } }
    }
}

private struct SelectableChartTranscript: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isEditable = false
        view.isSelectable = true
        view.font = .systemFont(ofSize: 14)
        view.textContainerInset = NSSize(width: 8, height: 8)
        view.string = text
        DispatchQueue.main.async {
            view.window?.makeFirstResponder(view)
            view.selectAll(nil)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let view = scroll.documentView as? NSTextView, view.string != text { view.string = text }
    }
}

private struct ChartMenuItem {
    let title: String
    let selected: Bool
    let action: () -> Void
}

private struct ChartMenuTrigger: NSViewRepresentable {
    let label: String
    let items: [ChartMenuItem]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton()
        button.title = ""
        button.isTransparent = true
        button.focusRingType = .default
        button.target = context.coordinator
        button.action = #selector(Coordinator.openMenu(_:))
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        button.setAccessibilityLabel(label)
        context.coordinator.items = items
    }

    @MainActor final class Coordinator: NSObject {
        var items: [ChartMenuItem] = []

        @objc func openMenu(_ button: NSButton) {
            let menu = NSMenu()
            for (index, item) in items.enumerated() {
                let entry = NSMenuItem(title: item.title, action: #selector(choose(_:)), keyEquivalent: "")
                entry.target = self
                entry.tag = index
                entry.state = item.selected ? .on : .off
                menu.addItem(entry)
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY : button.bounds.minY), in: button)
        }

        @objc func choose(_ item: NSMenuItem) {
            guard items.indices.contains(item.tag) else { return }
            items[item.tag].action()
        }
    }
}
