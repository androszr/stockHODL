import CoreGraphics
import Foundation
import Testing

@testable import StockHODL

private func point(t: Int, _ value: String, _ phase: SessionMarker? = nil) -> ChartPoint {
    ChartPoint(h: nil, l: nil, o: nil, p: phase, r: nil, t: t, v: value)
}

@Suite("Sparkline geometry")
@MainActor
struct SparklineTests {
    private let size = CGSize(width: 100, height: 40)

    @Test("a leading pre run and a trailing post run band the left and right edges")
    func bandsAtEdges() {
        let plotted = PlotPoints.map(
            [
                point(t: 0, "10", .pre), point(t: 1, "11", .pre), point(t: 2, "12"),
                point(t: 3, "13"), point(t: 4, "14", .post), point(t: 5, "15", .post),
            ],
            granularity: .intraday
        )
        let rects = Sparkline.bandRects(PlotPoints.spans(plotted), plottedCount: plotted.count, in: size)

        #expect(rects.count == 2)
        #expect(rects[0].minX == 0)
        #expect(rects[1].maxX == 100)
        #expect(rects.allSatisfy { $0.minY == 0 && $0.height == 40 })
    }

    @Test("no spans, or fewer than two points, gives no bands")
    func noBands() {
        #expect(Sparkline.bandRects([], plottedCount: 5, in: size).isEmpty)
        let span = PhaseSpan(phase: .pre, from: 0, to: 0)
        #expect(Sparkline.bandRects([span], plottedCount: 1, in: size).isEmpty)
    }

    @Test("fewer than two points draws nothing")
    func tooFewCoordinates() {
        let one = PlotPoints.map([point(t: 0, "10")], granularity: .intraday)
        #expect(Sparkline.coordinates(one, in: size).isEmpty)
        #expect(Sparkline.coordinates([], in: size).isEmpty)
    }

    @Test("a flat series sits mid-height")
    func flatIsMidHeight() {
        let flat = PlotPoints.map([point(t: 0, "10"), point(t: 1, "10"), point(t: 2, "10")], granularity: .intraday)
        let coordinates = Sparkline.coordinates(flat, in: size)
        #expect(coordinates.count == 3)
        #expect(coordinates.allSatisfy { abs($0.y - 20) < 0.001 })
    }
}
