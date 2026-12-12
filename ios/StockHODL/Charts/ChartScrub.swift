import CoreGraphics
import Foundation

/// What a press-and-hold reads off a chart: the instant, the value in the
/// chart's own unit, and the change from the chart's baseline, in money AND
/// percent. Every field is text already formatted from a decimal STRING —
/// the plotted float never reaches here.
struct ScrubReadout: Equatable, Sendable {
    /// "12 gru 14:35" — `ChartLabels.scrubbed`.
    let time: String
    /// "Pre-market" / "After hours", when the point is outside the regular session.
    let phase: String?
    /// The value at the point: "231,10 USD", or "—" when it will not parse.
    let value: String
    /// "+1 302,10 zł  +0,24% since 04:00", nil when there is no honest change.
    let change: String?
    let changeDirection: Direction
    /// `change` as VoiceOver would read it ("pp" spelled out).
    let spokenChange: String?
}

/// The pure half of press-and-hold scrubbing: lookups, placement maths and the
/// readout builder, shared by every chart so each says the same thing the same
/// way (plans/2026-12-12-press-and-hold-chart-readout.md).
///
/// No float initialiser lives here. The only floating-point work is the
/// x-axis search, which is geometry, never shown and never fed into a figure.
enum ChartScrub {
    /// How long a finger must rest before a compact chart starts reading.
    static let holdDuration: Double = 0.3
    /// How far it may wander during that wait before the scroll view wins.
    static let holdTravel: CGFloat = 10

    /// The index of the x nearest `x`. Ties go to the lower index; an empty
    /// list answers nil. Generic so the `Double` x of a `PlotPoint` and the
    /// `CGFloat` x of a card sample are both searched with no conversion.
    static func nearestIndex<T: BinaryFloatingPoint>(to x: T, in xs: [T]) -> Int? {
        guard !xs.isEmpty else { return nil }
        var best = 0
        var bestDistance = abs(xs[0] - x)
        for index in 1..<xs.count {
            let distance = abs(xs[index] - x)
            if distance < bestDistance {
                best = index
                bestDistance = distance
            }
        }
        return best
    }

    /// The point under a finger on an EVENLY spaced line (the Dashboard's):
    /// `round(f × (count − 1))` clamped to the line. Nil under two points.
    static func evenIndex(atFraction f: CGFloat, count: Int) -> Int? {
        guard count >= 2 else { return nil }
        let raw = (f * CGFloat(count - 1)).rounded()
        return min(max(Int(raw), 0), count - 1)
    }

    /// Centred on the finger, then pushed back inside `minX...maxX` at both
    /// edges — a readout hanging off the side is unreadable exactly when the
    /// first and last points are the ones being inspected. A callout wider
    /// than the room starts at `minX`.
    static func calloutX(
        centeredOn x: CGFloat,
        calloutWidth: CGFloat,
        minX: CGFloat,
        maxX: CGFloat
    ) -> CGFloat {
        let ideal = x - calloutWidth / 2
        let last = max(minX, maxX - calloutWidth)
        return min(max(ideal, minX), last)
    }

    /// A chart value as the person reads it. From the decimal STRING, never
    /// the plotted float.
    static func label(_ raw: String, unit: ChartUnit, currency: String) -> String {
        guard let value = dec(raw) else { return "—" }
        switch unit {
        case .money: return fmtMoney(value, currency: currency)
        case .percent: return fmtPct(value)
        case .rate: return fmtDecimal(value, minFractionDigits: 4, maxFractionDigits: 4)
        }
    }

    /// The readout for `point`, its change measured from the window's first
    /// point (`plotted[0]`) — the same level as the dashed rule and the stroke.
    static func readout(
        point: PlotPoint,
        in plotted: [PlotPoint],
        unit: ChartUnit,
        currency: String,
        granularity: ChartRange.Granularity
    ) -> ScrubReadout {
        var change: String?
        var direction = Direction.neutral
        var spoken: String?
        if let delta = ChartChanges.sinceStart(of: point, in: plotted, unit: unit),
           let first = plotted.first, let last = plotted.last,
           let line = ChartChanges.scrubLine(
               delta,
               unit: unit,
               currency: currency,
               since: ChartLabels.since(first.t, granularity: granularity, spanMs: last.t - first.t)
           ) {
            change = line
            direction = ChartChanges.directionOf(delta, unit: unit, currency: currency)
            spoken = ChartChanges.spoken(line)
        }
        return ScrubReadout(
            time: ChartLabels.scrubbed(point.t, granularity: granularity),
            phase: point.phase.map { ChartLabels.phase($0) },
            value: label(point.raw, unit: unit, currency: currency),
            change: change,
            changeDirection: direction,
            spokenChange: spoken
        )
    }
}
