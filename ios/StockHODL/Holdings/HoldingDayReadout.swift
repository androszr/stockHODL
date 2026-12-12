import CoreGraphics
import Foundation

/// What a press-and-hold on a Holdings card's day chart says
/// (plans/2026-12-12-press-and-hold-chart-readout.md) — pure, so the words are
/// tested without a screen.
///
/// The change is measured from the previous official close the line is drawn
/// against, which the label names ("vs prev. close"). The percent is the
/// SERVER's `pct` for that point — the number the line itself is drawn from —
/// and the amount is `price − baseline` on `Decimal` from the decimal strings.
/// The formatted baseline text is never parsed.
enum HoldingDayReadout {
    /// The sample under a finger at `fraction` of the plot's width. X is TIME
    /// on the fixed window, so the samples are not evenly spaced and the
    /// nearest one is searched by x.
    static func sampleIndex(atFraction fraction: CGFloat, in samples: [HoldingDaySample]) -> Int? {
        ChartScrub.nearestIndex(to: fraction, in: samples.map(\.x))
    }

    static func make(sample: HoldingDaySample, baseline: String?, currency: String) -> ScrubReadout {
        let time = ChartLabels.scrubbed(sample.t, granularity: .intraday)
        let phase = sample.phase.map { ChartLabels.phase($0) }
        let percent = dec(sample.pct)
        let percentText = percent.map { fmtPct($0) } ?? "—"

        guard let price = sample.price.flatMap({ dec($0) }) else {
            // An older server or cache: the percent alone, honestly.
            let change = "\(percentText) vs prev. close"
            return ScrubReadout(
                time: time,
                phase: phase,
                value: percentText,
                change: change,
                changeDirection: percent.map(percentDirection) ?? .neutral,
                spokenChange: change
            )
        }

        let value = fmtMoney(price, currency: currency)
        if let base = baseline.flatMap({ dec($0) }) {
            let delta = ChartChange(absolute: price - base, percent: nil)
            let change = "\(ChartChanges.signedMoney(delta.absolute, currency: currency))  \(percentText) vs prev. close"
            return ScrubReadout(
                time: time,
                phase: phase,
                value: value,
                change: change,
                changeDirection: ChartChanges.directionOf(delta, unit: .money, currency: currency),
                spokenChange: change
            )
        }

        let change = "\(percentText) vs prev. close"
        return ScrubReadout(
            time: time,
            phase: phase,
            value: value,
            change: change,
            changeDirection: percent.map(percentDirection) ?? .neutral,
            spokenChange: change
        )
    }

    /// Colour for a percent, decided on the ROUNDED text like every other
    /// change figure: "0,00%" is neutral whatever hid behind it.
    private static func percentDirection(_ value: Decimal) -> Direction {
        ChartChanges.directionOf(ChartChange(absolute: value, percent: nil), unit: .percent, currency: "")
    }
}
