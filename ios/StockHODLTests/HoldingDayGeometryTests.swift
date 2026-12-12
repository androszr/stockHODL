import CoreGraphics
import Foundation
import Testing

@testable import StockHODL

private let window = LiveFixture.dayWindow
private let early = LiveFixture.dayEarlyOpenMs

private func point(_ pct: String, hours: Int, phase: SessionMarker? = nil) -> HoldingDayPoint {
    HoldingDayPoint(pct: pct, phase: phase, price: nil, t: early + hours * 3_600_000)
}

private func near(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 0.0001) -> Bool {
    abs(a - b) < tolerance
}

@Suite("Holding day geometry")
struct HoldingDayGeometryTests {
    @Test("x runs 0 at the early open to 1 at the late close, and the regular open is 5.5/16")
    func timeAxis() throws {
        let shape = try #require(PlotPoints.holdingDay([
            HoldingDayPoint(pct: "1", phase: nil, price: nil, t: window.earlyOpenMs),
            HoldingDayPoint(pct: "2", phase: nil, price: nil, t: window.regularOpenMs),
            HoldingDayPoint(pct: "3", phase: nil, price: nil, t: window.lateCloseMs - 1),
        ], window: window))
        #expect(near(shape.points[0].x, 0))
        #expect(near(shape.points[1].x, 5.5 / 16))
        #expect(shape.points[2].x > 0.999 && shape.points[2].x <= 1)
    }

    @Test("points outside the window are dropped")
    func outsideDropped() throws {
        let shape = try #require(PlotPoints.holdingDay([
            HoldingDayPoint(pct: "1", phase: nil, price: nil, t: window.earlyOpenMs - 1),
            point("1", hours: 2),
            point("2", hours: 3),
            HoldingDayPoint(pct: "9", phase: nil, price: nil, t: window.lateCloseMs),
        ], window: window))
        #expect(shape.points.count == 2)
    }

    @Test("zero is always in the domain for an all-positive and an all-negative day")
    func zeroInDomain() throws {
        let up = try #require(PlotPoints.holdingDay([point("1", hours: 2), point("3", hours: 4)], window: window))
        #expect(up.zeroY > 0 && up.zeroY < 1)
        #expect(up.points.allSatisfy { $0.y < up.zeroY })

        let down = try #require(PlotPoints.holdingDay([point("-1", hours: 2), point("-3", hours: 4)], window: window))
        #expect(down.zeroY > 0 && down.zeroY < 1)
        #expect(down.points.allSatisfy { $0.y > down.zeroY })
    }

    @Test("a tiny day spans at most a tenth of the height")
    func floorSpan() throws {
        let shape = try #require(PlotPoints.holdingDay([point("0.05", hours: 2), point("-0.05", hours: 4)], window: window))
        let ys = shape.points.map(\.y)
        #expect(ys.max()! - ys.min()! <= 0.1)
    }

    @Test("a flat day at zero puts the baseline mid-row")
    func flatAtZero() throws {
        let shape = try #require(PlotPoints.holdingDay([point("0", hours: 2), point("0", hours: 4)], window: window))
        #expect(near(shape.zeroY, 0.5))
    }

    @Test("an unparseable percent is dropped, never zeroed")
    func unparseableDropped() throws {
        let shape = try #require(PlotPoints.holdingDay([
            point("1,5", hours: 2), point("1", hours: 3), point("2", hours: 4),
        ], window: window))
        #expect(shape.points.count == 2)
        // A zeroed point would sit ON the baseline.
        #expect(shape.points.allSatisfy { !near($0.y, shape.zeroY) })
    }

    @Test("one point draws no line but keeps the baseline frame")
    func onePoint() throws {
        let shape = try #require(PlotPoints.holdingDay([point("1", hours: 2)], window: window))
        #expect(shape.points.isEmpty)
        #expect(shape.zeroY > 0 && shape.zeroY < 1)
        #expect(shape.preBand != nil)
    }

    @Test("a degenerate window is nil")
    func degenerateWindow() {
        let bad = HoldingsDayTradingWindow(
            earlyOpenMs: 10, lateCloseMs: 10, regularCloseMs: 10, regularOpenMs: 10
        )
        #expect(PlotPoints.holdingDay([point("1", hours: 1)], window: bad) == nil)
    }

    @Test("the bands follow the window")
    func bands() throws {
        let shape = try #require(PlotPoints.holdingDay([], window: window))
        #expect(near(shape.preBand!.lowerBound, 0))
        #expect(near(shape.preBand!.upperBound, 5.5 / 16))
        #expect(near(shape.postBand!.lowerBound, 12.0 / 16))
        #expect(near(shape.postBand!.upperBound, 1))
    }

    @Test("an early-close day's bands end where the server says")
    func earlyCloseBands() throws {
        // 13:00 close, 17:00 end: 9 h after the 04:00 start of a 13 h window.
        let half = HoldingsDayTradingWindow(
            earlyOpenMs: early,
            lateCloseMs: early + 13 * 3_600_000,
            regularCloseMs: early + 9 * 3_600_000,
            regularOpenMs: early + 5 * 3_600_000 + 1_800_000
        )
        let shape = try #require(PlotPoints.holdingDay([], window: half))
        #expect(near(shape.postBand!.lowerBound, 9.0 / 13))
        #expect(near(shape.preBand!.upperBound, 5.5 / 13))
    }

    @Test("extended runs cover exactly the tagged points")
    func extendedRuns() throws {
        let shape = try #require(PlotPoints.holdingDay([
            point("1", hours: 1, phase: .pre),
            point("1", hours: 2, phase: .pre),
            point("2", hours: 6),
            point("2", hours: 7),
            point("3", hours: 13, phase: .post),
            point("3", hours: 14, phase: .post),
        ], window: window))
        #expect(shape.extendedRuns.count == 2)
        #expect(near(shape.extendedRuns[0].lowerBound, 1.0 / 16))
        #expect(near(shape.extendedRuns[0].upperBound, 2.0 / 16))
        #expect(near(shape.extendedRuns[1].lowerBound, 13.0 / 16))
        #expect(near(shape.extendedRuns[1].upperBound, 14.0 / 16))
    }

    @Test("no tagged points means no extended runs")
    func noRuns() throws {
        let shape = try #require(PlotPoints.holdingDay([point("1", hours: 6), point("2", hours: 7)], window: window))
        #expect(shape.extendedRuns.isEmpty)
    }

    // MARK: samples (press-and-hold readout)

    @Test("samples line up one for one with the drawn points")
    func samplesAligned() throws {
        let shape = try #require(PlotPoints.holdingDay([
            point("1", hours: 2), point("2", hours: 3), point("3", hours: 4),
        ], window: window))
        #expect(shape.samples.count == shape.points.count)
        for (sample, drawn) in zip(shape.samples, shape.points) {
            #expect(near(sample.x, drawn.x))
        }
    }

    @Test("an unparseable percent is dropped from the samples too")
    func samplesDropUnparseable() throws {
        let shape = try #require(PlotPoints.holdingDay([
            point("1,5", hours: 2), point("1", hours: 3), point("2", hours: 4),
        ], window: window))
        #expect(shape.samples.count == 2)
        #expect(shape.samples.map(\.pct) == ["1", "2"])
    }

    @Test("a point outside the window is dropped from the samples too")
    func samplesDropOutside() throws {
        let shape = try #require(PlotPoints.holdingDay([
            HoldingDayPoint(pct: "9", phase: nil, price: "1", t: window.earlyOpenMs - 1),
            point("1", hours: 2),
            point("2", hours: 3),
        ], window: window))
        #expect(shape.samples.count == shape.points.count)
        #expect(shape.samples.count == 2)
    }

    @Test("a sample keeps the input strings and phase unchanged")
    func samplesKeepStrings() throws {
        let shape = try #require(PlotPoints.holdingDay([
            HoldingDayPoint(pct: "0.54000000", phase: .pre, price: "231.10000000", t: early + 2 * 3_600_000),
            HoldingDayPoint(pct: "-1.20000000", phase: nil, price: nil, t: early + 6 * 3_600_000),
        ], window: window))
        #expect(shape.samples[0].pct == "0.54000000")
        #expect(shape.samples[0].price == "231.10000000")
        #expect(shape.samples[0].phase == .pre)
        #expect(shape.samples[0].t == early + 2 * 3_600_000)
        #expect(shape.samples[1].price == nil)
    }

    @Test("fewer than two parsed points leave both empty")
    func samplesEmptyWithOnePoint() throws {
        let shape = try #require(PlotPoints.holdingDay([point("1", hours: 2)], window: window))
        #expect(shape.points.isEmpty)
        #expect(shape.samples.isEmpty)
    }
}
