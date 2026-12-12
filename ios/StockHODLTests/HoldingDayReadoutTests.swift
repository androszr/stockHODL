import CoreGraphics
import Foundation
import Testing

@testable import StockHODL

private func sample(
    x: CGFloat = 0.5, t: Int = LiveFixture.dayEarlyOpenMs + 6 * 3_600_000,
    pct: String = "0.54000000", price: String? = "231.10000000", phase: SessionMarker? = nil
) -> HoldingDaySample {
    HoldingDaySample(x: x, t: t, pct: pct, price: price, phase: phase)
}

/// Separators are escapes, never typed: pl-PL groups and gaps with U+00A0.
@Suite("Holding day readout")
struct HoldingDayReadoutTests {
    // MARK: sampleIndex

    @Test("the nearest sample by time on an unevenly spaced day")
    func nearestByTime() {
        // A pre-market gap: 0.0, 0.05, then nothing until 0.6.
        let samples = [sample(x: 0.0), sample(x: 0.05), sample(x: 0.6), sample(x: 0.7)]
        #expect(HoldingDayReadout.sampleIndex(atFraction: 0.04, in: samples) == 1)
        #expect(HoldingDayReadout.sampleIndex(atFraction: 0.3, in: samples) == 1)
        #expect(HoldingDayReadout.sampleIndex(atFraction: 0.4, in: samples) == 2)
    }

    @Test("a finger outside the plot clamps to the ends")
    func clamps() {
        let samples = [sample(x: 0.1), sample(x: 0.9)]
        #expect(HoldingDayReadout.sampleIndex(atFraction: -2, in: samples) == 0)
        #expect(HoldingDayReadout.sampleIndex(atFraction: 3, in: samples) == 1)
    }

    @Test("no samples, no index")
    func none() {
        #expect(HoldingDayReadout.sampleIndex(atFraction: 0.5, in: []) == nil)
    }

    // MARK: make

    @Test("price and baseline: the share price, its change in money and percent")
    func priceAndBaseline() {
        let readout = HoldingDayReadout.make(sample: sample(), baseline: "229.86000000", currency: "USD")
        #expect(readout.value == "231,10\u{00A0}USD")
        #expect(readout.change == "+1,24\u{00A0}USD  +0,54% vs prev. close")
        #expect(readout.changeDirection == .gain)
    }

    @Test("a price below the baseline is a minus and a loss")
    func belowBaseline() {
        let readout = HoldingDayReadout.make(
            sample: sample(pct: "-0.80000000", price: "228.00000000"), baseline: "229.86000000", currency: "USD"
        )
        #expect(readout.change == "-1,86\u{00A0}USD  -0,80% vs prev. close")
        #expect(readout.changeDirection == .loss)
    }

    @Test("a price at the baseline is a neutral zero")
    func atBaseline() {
        let readout = HoldingDayReadout.make(
            sample: sample(pct: "0", price: "229.86000000"), baseline: "229.86000000", currency: "USD"
        )
        #expect(readout.change == "0,00\u{00A0}USD  0,00% vs prev. close")
        #expect(readout.changeDirection == .neutral)
    }

    @Test("with no price the percent stands alone")
    func noPrice() {
        let readout = HoldingDayReadout.make(sample: sample(price: nil), baseline: "229.86", currency: "USD")
        #expect(readout.value == "+0,54%")
        #expect(readout.change == "+0,54% vs prev. close")
        #expect(readout.changeDirection == .gain)
    }

    @Test("with no baseline the percent is the whole change")
    func noBaseline() {
        let readout = HoldingDayReadout.make(sample: sample(), baseline: nil, currency: "USD")
        #expect(readout.value == "231,10\u{00A0}USD")
        #expect(readout.change == "+0,54% vs prev. close")
    }

    @Test("an unparsable price falls back to the percent")
    func unparsablePrice() {
        let readout = HoldingDayReadout.make(sample: sample(price: "n/a"), baseline: "229.86", currency: "USD")
        #expect(readout.value == "+0,54%")
        #expect(readout.change == "+0,54% vs prev. close")
    }

    @Test("a pre-market point names its session")
    func phaseNamed() {
        let readout = HoldingDayReadout.make(sample: sample(phase: .pre), baseline: "229.86", currency: "USD")
        #expect(readout.phase == "Pre-market")
        #expect(HoldingDayReadout.make(sample: sample(), baseline: "229.86", currency: "USD").phase == nil)
    }

    @Test("the time prints two-digit minutes")
    func twoDigitMinutes() {
        // 09:05 UTC-ish: whatever the device zone, the minute is two digits.
        let readout = HoldingDayReadout.make(
            sample: sample(t: 1_796_202_000_000 + 5 * 60_000), baseline: nil, currency: "USD"
        )
        #expect(readout.time.range(of: #"\d{2}:\d{2}"#, options: .regularExpression) != nil)
    }
}
