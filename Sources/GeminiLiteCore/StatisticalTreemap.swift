import Foundation

public struct StatisticTile: Sendable {
    public var point: StatisticalPoint
    public var x: Double; public var y: Double; public var width: Double; public var height: Double
}
/// Squarified areas, calculated from nonnegative source values. Coordinates are
/// normalized to the supplied frame; no decorative rectangles imply fake data.
public enum StatisticalTreemap {
    public static func layout(_ points: [StatisticalPoint], width: Double, height: Double) -> [StatisticTile] {
        let points = points.filter { $0.value > 0 && $0.value.isFinite }.sorted { $0.value > $1.value }
        let total = points.reduce(0) { $0 + $1.value }
        guard total > 0, total.isFinite, width > 0, height > 0 else { return [] }
        var values = points.map { ($0, $0.value / total * width * height) }, result: [StatisticTile] = []
        var x = 0.0, y = 0.0, w = width, h = height
        func worst(_ row: [(StatisticalPoint, Double)], side: Double) -> Double {
            guard !row.isEmpty, side > 0 else { return .infinity }
            let sum = row.reduce(0) { $0 + $1.1 }, largest = row.map { $0.1 }.max()!, smallest = row.map { $0.1 }.min()!
            return max(side * side * largest / (sum * sum), sum * sum / (side * side * smallest))
        }
        while !values.isEmpty, w > 0, h > 0 {
            var row = [values.removeFirst()]
            while let first = values.first, worst(row + [first], side: min(w, h)) <= worst(row, side: min(w, h)) { row.append(values.removeFirst()) }
            let area = row.reduce(0) { $0 + $1.1 }
            if w >= h {
                let strip = min(w, area / h); var offset = y
                for item in row { let length = item.1 / strip; result.append(.init(point: item.0, x: x, y: offset, width: strip, height: length)); offset += length }
                x += strip; w = max(0, w - strip)
            } else {
                let strip = min(h, area / w); var offset = x
                for item in row { let length = item.1 / strip; result.append(.init(point: item.0, x: offset, y: y, width: length, height: strip)); offset += length }
                y += strip; h = max(0, h - strip)
            }
        }
        return result
    }
}
