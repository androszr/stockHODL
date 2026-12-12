import Foundation
import Testing

@testable import StockHODL

private func line(
    _ state: HoldingDayLineState,
    direction: Direction = .neutral,
    baseline: String? = "187,40 USD",
    last: String? = nil,
    lastPhase: SessionMarker? = nil,
    points: [HoldingDayPoint] = [],
    decimalBaseline: String? = nil,
    currency: String? = nil
) -> HoldingDayLine {
    HoldingDayLine(
        baseline: decimalBaseline, baselineText: baseline, currency: currency, direction: direction,
        highPctText: last == nil ? nil : "+1,80%", instrumentId: "i1",
        lastPctText: last, lastPhase: lastPhase,
        lowPctText: last == nil ? nil : "-0,50%", points: points, state: state
    )
}

private func payload(live: Bool = false, lines: [HoldingDayLine] = []) -> HoldingsDayLines {
    HoldingsDayLines(
        delaySeconds: 900, lines: lines, live: live,
        sessionDate: "2026-12-02", window: LiveFixture.dayWindow
    )
}

private func model(_ line: HoldingDayLine, live: Bool = false) -> HoldingDayChartModel? {
    HoldingDayChartModel.make(line: line, payload: payload(live: live, lines: [line]), shape: nil)
}

@Suite("Holding day chart model")
struct HoldingDayChartModelTests {
    @Test("an unsupported line makes no chart")
    func unsupported() {
        #expect(model(line(.unsupported)) == nil)
    }

    @Test("ok caption names the previous close")
    func okCaption() {
        let m = model(line(.ok, direction: .gain, last: "+1,24%"))
        #expect(m?.caption == "vs prev. close 187,40 USD")
    }

    @Test("no trades reads differently live and closed")
    func noTrades() {
        #expect(model(line(.noTrades), live: true)?.caption == "No trades yet · prev. close 187,40 USD")
        #expect(model(line(.noTrades), live: false)?.caption == "No trades · prev. close 187,40 USD")
        #expect(model(line(.noTrades, baseline: nil), live: true)?.caption == "No trades yet")
    }

    @Test("missing figures show a dash and a reason, never 0,00")
    func dashes() {
        let noBase = model(line(.noBaseline, baseline: nil))
        let split = model(line(.split, baseline: nil), live: true)
        #expect(noBase?.caption == "— · no previous close")
        #expect(split?.caption == "— · split today")
        for m in [noBase, split, model(line(.noTrades), live: true)] {
            #expect(m?.caption.contains("0,00") == false)
        }
    }

    @Test("above, below and at come from the server's direction")
    func direction() {
        let up = model(line(.ok, direction: .gain, last: "+1,24%"), live: true)?.spoken
        let down = model(line(.ok, direction: .loss, last: "-0,80%"), live: true)?.spoken
        let flat = model(line(.ok, direction: .neutral, last: "0,00%"), live: true)?.spoken
        #expect(up?.contains("1,24% above the previous close of 187,40 USD") == true)
        #expect(down?.contains("0,80% below the previous close of 187,40 USD") == true)
        #expect(flat?.contains("at the previous close of 187,40 USD") == true)
    }

    @Test("the sentence carries the range and the live day word")
    func range() {
        let spoken = model(line(.ok, direction: .gain, last: "+1,24%"), live: true)?.spoken
        #expect(spoken?.hasPrefix("Day chart, today:") == true)
        #expect(spoken?.contains("range -0,50% to +1,80%") == true)
        let closed = model(line(.ok, direction: .gain, last: "+1,24%"), live: false)?.spoken
        #expect(closed?.hasPrefix("Day chart, last trading day:") == true)
    }

    @Test("after hours is named when the last trade was one")
    func afterHours() {
        let post = model(line(.ok, direction: .gain, last: "+1,24%", lastPhase: .post))?.spoken
        #expect(post?.contains("last trade after hours") == true)
        let regular = model(line(.ok, direction: .gain, last: "+1,24%"))?.spoken
        #expect(regular?.contains("last trade") == false)
    }

    @Test("the sentence says which sessions the line includes")
    func includes() {
        let points = [
            HoldingDayPoint(pct: "1", phase: .pre, price: nil, t: 1),
            HoldingDayPoint(pct: "1", phase: .post, price: nil, t: 2),
        ]
        let spoken = model(line(.ok, direction: .gain, last: "+1,24%", points: points))?.spoken
        #expect(spoken?.contains("includes pre-market and after hours") == true)
    }

    @Test("a non-ok line speaks its caption")
    func nonOkSpoken() {
        let spoken = model(line(.noTrades), live: true)?.spoken
        #expect(spoken == "Day chart, today: No trades yet, prev. close 187,40 USD.")
    }

    @Test("muting changes only the muted flag")
    func muting() {
        let base = model(line(.ok, direction: .gain, last: "+1,24%"))!
        let muted = base.withMuted(true)
        #expect(muted.muted)
        #expect(muted.caption == base.caption && muted.spoken == base.spoken)
    }

    @Test("legend says today when live on today, else the date and market closed")
    func legendToday() {
        let live = HoldingDayChartModel.legend(
            sessionDate: "2026-12-02", live: true, todayNY: "2026-12-02", phases: [.pre, .post]
        )
        #expect(live == "Day charts · today · shaded: pre-market, after hours")
        let closed = HoldingDayChartModel.legend(
            sessionDate: "2026-12-02", live: false, todayNY: "2026-12-04", phases: []
        )
        #expect(closed.contains("market closed"))
        #expect(!closed.contains("today"))
        #expect(!closed.contains("shaded"))
    }

    @Test("legend names only the phases present")
    func legendPhases() {
        let onlyPost = HoldingDayChartModel.legend(
            sessionDate: "2026-12-02", live: true, todayNY: "2026-12-02", phases: [.post]
        )
        #expect(onlyPost.contains("after hours"))
        #expect(!onlyPost.contains("pre-market"))
    }

    @Test("the model carries the line's decimal baseline and currency")
    func carriesBaseline() {
        let m = model(line(.ok, direction: .gain, last: "+1,24%", decimalBaseline: "187.40000000", currency: "USD"))
        #expect(m?.baseline == "187.40000000")
        #expect(m?.currency == "USD")
        #expect(m?.withMuted(true).baseline == "187.40000000")
    }

    @Test("currency falls back to USD when the line has none")
    func currencyFallback() {
        let m = model(line(.ok, direction: .gain, last: "+1,24%"))
        #expect(m?.baseline == nil)
        #expect(m?.currency == "USD")
    }

    @Test("the new fields leave the caption and the sentence as they were")
    func wordsUnchanged() {
        let plain = model(line(.ok, direction: .gain, last: "+1,24%"), live: true)
        let rich = model(
            line(.ok, direction: .gain, last: "+1,24%", decimalBaseline: "187.40000000", currency: "USD"),
            live: true
        )
        #expect(plain?.caption == rich?.caption)
        #expect(plain?.spoken == rich?.spoken)
    }

    @Test("legend without a title is unchanged; with one it leads the line")
    func legendTitle() {
        let plain = HoldingDayChartModel.legend(
            sessionDate: "2026-12-02", live: true, todayNY: "2026-12-02", phases: []
        )
        #expect(plain == "Day charts · today")
        let titled = HoldingDayChartModel.legend(
            sessionDate: "2026-12-02", live: true, todayNY: "2026-12-02", phases: [],
            title: "Underlying day charts"
        )
        #expect(titled == "Underlying day charts · today")
    }

    @Test("a titled legend keeps the closed-market wording")
    func legendTitleClosed() {
        let titled = HoldingDayChartModel.legend(
            sessionDate: "2026-12-02", live: false, todayNY: "2026-12-04", phases: [],
            title: "Underlying day charts"
        )
        #expect(titled.hasPrefix("Underlying day charts · "))
        #expect(titled.contains("market closed"))
    }
}
