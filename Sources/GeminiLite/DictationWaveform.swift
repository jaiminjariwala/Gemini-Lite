import SwiftUI

struct WaveformSample {
    let time: TimeInterval
    let level: CGFloat
}

/// Bars retain their identities and travel continuously through the viewport.
/// Audio samples determine their heights; the display clock determines motion.
struct DictationWaveform: View {
    let samples: [WaveformSample]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let now = timeline.date.timeIntervalSinceReferenceDate - 0.05
                let spacing: CGFloat = 5
                let speed: CGFloat = 36
                let interval = Double(spacing / speed)
                let newest = floor(now / interval)
                let count = Int(ceil(size.width / spacing)) + 2
                for offset in 0..<count {
                    let timestamp = (newest - Double(offset)) * interval
                    let x = size.width - CGFloat(now - timestamp) * speed
                    guard x >= -2, x <= size.width + 2 else { continue }
                    let amplitude = level(at: timestamp)
                    let height = 3 + amplitude * 25
                    let rect = CGRect(x: x - 1, y: (size.height - height) / 2, width: 2, height: height)
                    // Subtle edge fades avoid bars popping into or out of view.
                    let fade = min(1, max(0, min(x / 12, (size.width - x) / 8)))
                    context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(.secondary.opacity(0.48 * fade)))
                }
            }
        }.clipped().accessibilityHidden(true)
    }
    private func level(at time: TimeInterval) -> CGFloat {
        guard let first = samples.first, let last = samples.last else { return 0.06 }
        if time < first.time { return 0.06 }
        if time >= last.time { return last.level }
        // Interpolate between real microphone readings rather than reshaping
        // the whole row whenever an array shifts by one position.
        var low = 0, high = samples.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if samples[middle].time <= time { low = middle } else { high = middle }
        }
        let before = samples[low], after = samples[high]
        let fraction = CGFloat((time - before.time) / max(0.0001, after.time - before.time))
        return before.level + (after.level - before.level) * fraction
    }
}
