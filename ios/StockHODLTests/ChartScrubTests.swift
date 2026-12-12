import CoreGraphics
import Foundation
import Testing

@testable import StockHODL

private func plot(_ raw: String, t: Int, phase: SessionMarker? = nil) -> PlotPoint {
    PlotPoint(index: 0, t: t, x: 0, y: 0, raw: raw, phase: phase, candle: nil)
}

/// Separators are escapes, never typed: pl-PL groups and gaps with U+00A0.
@Suite("Chart scrub")
struct ChartScrubTests {
    // MARK: nearestIndex

    @Test("an empty list has no nearest point")
    func nearestEmpty() {
        #expect(ChartScrub.nearestIndex(to: 1.0, in: [Double]()) == nil)
    }

    @Test("one value is always the nearest")
    func nearestSingle() {
        #expect(ChartScrub.nearestIndex(to: 99.0, in: [3.0]) == 0)
    }

    @Test("an exact hit wins")
    func nearestExact() {
        #expect(ChartScrub.nearestIndex(to: 2.0, in: [0.0, 1.0, 2.0, 3.0]) == 2)
    }

    @Test("between two values, the nearer one")
    func nearestBetween() {
        #expect(ChartScrub.nearestIndex(to: 1.2, in: [0.0, 1.0, 2.0]) == 1)
        #expect(ChartScrub.nearestIndex(to: 1.8, in: [0.0, 1.0, 2.0]) == 2)
    }

    @Test("an exact midpoint goes to the lower index")
    func nearestTie() {
        #expect(ChartScrub.nearestIndex(to: 1.5, in: [1.0, 2.0]) == 0)
    }

    @Test("left of the first and right of the last clamp to the ends")
    func nearestOutside() {
        #expect(ChartScrub.nearestIndex(to: -5.0, in: [1.0, 2.0, 3.0]) == 0)
        #expect(ChartScrub.nearestIndex(to: 50.0, in: [1.0, 2.0, 3.0]) == 2)
    }

    @Test("it searches CGFloat x as well as Double x")
    func nearestCGFloat() {
        let xs: [CGFloat] = [0, 0.1, 0.8]
        #expect(ChartScrub.nearestIndex(to: CGFloat(0.7), in: xs) == 2)
    }

    // MARK: evenIndex

    @Test("fewer than two points cannot be read")
    func evenTooFew() {
        #expect(ChartScrub.evenIndex(atFraction: 0.5, count: 0) == nil)
        #expect(ChartScrub.evenIndex(atFraction: 0.5, count: 1) == nil)
    }

    @Test("the ends and the middle of an evenly spaced line")
    func evenPositions() {
        #expect(ChartScrub.evenIndex(atFraction: 0, count: 5) == 0)
        #expect(ChartScrub.evenIndex(atFraction: 1, count: 5) == 4)
        #expect(ChartScrub.evenIndex(atFraction: 0.5, count: 5) == 2)
    }

    @Test("a finger past either end clamps")
    func evenClamps() {
        #expect(ChartScrub.evenIndex(atFraction: -0.4, count: 5) == 0)
        #expect(ChartScrub.evenIndex(atFraction: 1.7, count: 5) == 4)
    }

    // MARK: calloutX

    @Test("the callout centres on the finger when there is room")
    func calloutCentred() {
        #expect(ChartScrub.calloutX(centeredOn: 100, calloutWidth: 40, minX: 0, maxX: 200) == 80)
    }

    @Test("the callout is pushed back at the left edge")
    func calloutLeft() {
        #expect(ChartScrub.calloutX(centeredOn: 5, calloutWidth: 40, minX: 0, maxX: 200) == 0)
    }

    @Test("the callout is pushed back at the right edge")
    func calloutRight() {
        #expect(ChartScrub.calloutX(centeredOn: 198, calloutWidth: 40, minX: 0, maxX: 200) == 160)
    }

    @Test("a callout wider than the plot starts at the left edge")
    func calloutWider() {
        #expect(ChartScrub.calloutX(centeredOn: 50, calloutWidth: 300, minX: 10, maxX: 200) == 10)
    }

    // MARK: readout

    @Test("money: the amount and the percent since the window's first point")
    func readoutMoney() throws {
        let plotted = [plot("1000", t: 1_700_000_000_000), plot("1302.10", t: 1_700_000_900_000)]
        let readout = ChartScrub.readout(
            point: plotted[1], in: plotted, unit: .money, currency: "PLN", granularity: .intraday
        )
        let change = try #require(readout.change)
        #expect(change.hasPrefix("+302,10\u{00A0}zł  +30,21% since "))
        #expect(readout.value == "1\u{00A0}302,10\u{00A0}zł")
        #expect(readout.changeDirection == .gain)
        #expect(readout.spokenChange == change)
    }

    @Test("the first point itself reads a flat, neutral zero")
    func readoutFirstPoint() throws {
        let plotted = [plot("1000", t: 1), plot("1100", t: 2)]
        let readout = ChartScrub.readout(
            point: plotted[0], in: plotted, unit: .money, currency: "PLN", granularity: .daily
        )
        let change = try #require(readout.change)
        #expect(change.hasPrefix("0,00\u{00A0}zł  0,00% since "))
        #expect(readout.changeDirection == .neutral)
    }

    @Test("a loss reads a minus sign and a loss direction")
    func readoutLoss() throws {
        let plotted = [plot("100", t: 1), plot("90", t: 2)]
        let readout = ChartScrub.readout(
            point: plotted[1], in: plotted, unit: .money, currency: "USD", granularity: .daily
        )
        #expect(try #require(readout.change).hasPrefix("-10,00\u{00A0}USD  -10,00% since "))
        #expect(readout.changeDirection == .loss)
    }

    @Test("a zero baseline has an amount and no percent")
    func readoutZeroBaseline() throws {
        let plotted = [plot("0", t: 1), plot("50", t: 2)]
        let readout = ChartScrub.readout(
            point: plotted[1], in: plotted, unit: .money, currency: "PLN", granularity: .daily
        )
        #expect(try #require(readout.change).hasPrefix("+50,00\u{00A0}zł since "))
    }

    @Test("a percent chart reads percentage points")
    func readoutPercent() throws {
        let plotted = [plot("0", t: 1), plot("3.12", t: 2)]
        let readout = ChartScrub.readout(
            point: plotted[1], in: plotted, unit: .percent, currency: "USD", granularity: .daily
        )
        #expect(try #require(readout.change).hasPrefix("+3,12\u{00A0}pp since "))
        #expect(try #require(readout.spokenChange).contains("percentage points"))
    }

    @Test("a rate reads four digits and its percent")
    func readoutRate() throws {
        let plotted = [plot("3.7500", t: 1), plot("3.7955", t: 2)]
        let readout = ChartScrub.readout(
            point: plotted[1], in: plotted, unit: .rate, currency: "PLN", granularity: .daily
        )
        #expect(try #require(readout.change).hasPrefix("+0,0455  +1,21% since "))
        #expect(readout.value == "3,7955")
    }

    @Test("a post-market point names its session")
    func readoutPhase() {
        let plotted = [plot("100", t: 1), plot("101", t: 2, phase: .post)]
        let readout = ChartScrub.readout(
            point: plotted[1], in: plotted, unit: .money, currency: "USD", granularity: .intraday
        )
        #expect(readout.phase == "After hours")
        let regular = ChartScrub.readout(
            point: plotted[0], in: plotted, unit: .money, currency: "USD", granularity: .intraday
        )
        #expect(regular.phase == nil)
    }

    @Test("an unparsable raw value prints a dash, never a zero")
    func readoutUnparsable() {
        let plotted = [plot("100", t: 1), plot("oops", t: 2)]
        let readout = ChartScrub.readout(
            point: plotted[1], in: plotted, unit: .money, currency: "USD", granularity: .daily
        )
        #expect(readout.value == "—")
        #expect(readout.change == nil)
    }
}
