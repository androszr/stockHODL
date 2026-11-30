import Foundation
import Testing

@testable import StockHODL

@Suite("Performance calendar model")
struct PerformanceCalendarModelTests {
    typealias F = PerformanceFixtures

    @Test("a month starting on a Wednesday has two leading empty slots, rows of five")
    func leadingSlots() {
        let month = F.response(month: "2026-07", days: [
            F.day("2026-07-01", weekday: 3, stocks: F.figure("+1,00 zł", compact: "+1"), both: F.figure("+1,00 zł", compact: "+1")),
            F.day("2026-07-02", weekday: 4),
            F.day("2026-07-03", weekday: 5),
            F.day("2026-07-06", weekday: 1),
            F.day("2026-07-07", weekday: 2),
        ])
        let weeks = PerformanceCalendarModel.weeks(for: month, mode: .both)
        #expect(weeks.count == 2)
        #expect(weeks.allSatisfy { $0.count == 5 })
        #expect(weeks[0][0] == nil && weeks[0][1] == nil)
        #expect(weeks[0][2]?.day == "2026-07-01")
        #expect(weeks[1][0]?.day == "2026-07-06")
        #expect(weeks[1][2] == nil)
    }

    @Test("weekends never appear and every day of the fixture month lands once")
    func noWeekends() {
        let month = DemoBook.performanceMonth
        let cells = PerformanceCalendarModel.weeks(for: month, mode: .both).joined().compactMap { $0 }
        #expect(cells.count == month.days.count)
        #expect(Set(cells.map(\.day)).count == cells.count)
        #expect(!cells.contains { $0.day == "2026-11-07" || $0.day == "2026-11-08" })
    }

    @Test("a closed day with no figure shows a dash; open, future and holiday show nothing and are muted")
    func nonResultCells() {
        let dash = PerformanceCalendarModel.cell(for: F.day("2026-11-10", weekday: 2), mode: .both)
        #expect(dash.text == "—")
        #expect(!dash.isMuted)
        #expect(dash.fill == .none)
        for status in [PerformanceDayStatus.performanceDayStatusOpen, .future, .holiday] {
            let cell = PerformanceCalendarModel.cell(for: F.day("2026-11-11", weekday: 3, status: status), mode: .both)
            #expect(cell.text == "")
            #expect(cell.isMuted)
            #expect(cell.fill == .none)
        }
    }

    @Test("a gain fills with the gain colour and a loss with the loss colour, the sign stays in the text")
    func fills() {
        let gain = PerformanceCalendarModel.cell(
            for: F.day("2026-11-10", weekday: 2, both: F.figure("+1 235,00 zł", compact: "+1 235")), mode: .both)
        let loss = PerformanceCalendarModel.cell(
            for: F.day("2026-11-11", weekday: 3, both: F.figure("-420,00 zł", compact: "-420", direction: .loss)), mode: .both)
        #expect(gain.fill == .gain && gain.text == "+1 235")
        #expect(loss.fill == .loss && loss.text == "-420")
    }

    @Test("a tiny gain keeps its sign and its fill")
    func tinyMove() {
        let cell = PerformanceCalendarModel.cell(
            for: F.day("2026-11-10", weekday: 2, both: F.figure("+0,40 zł", compact: "+0")), mode: .both)
        #expect(cell.text == "+0")
        #expect(cell.fill == .gain)
    }

    @Test("an estimated figure gets an approximately prefix and says so to VoiceOver")
    func estimated() {
        let cell = PerformanceCalendarModel.cell(
            for: F.day("2026-11-20", weekday: 5, both: F.figure("+12,00 zł", compact: "+12", estimated: true)), mode: .both)
        #expect(cell.text == "≈+12")
        #expect(cell.badge == .estimated)
        #expect(cell.accessibilityLabel == "Friday 20 November, +12 złoty, estimated")
    }

    @Test("a partial figure carries a badge and the word incomplete")
    func partial() {
        let cell = PerformanceCalendarModel.cell(
            for: F.day("2026-11-11", weekday: 3, both: F.figure("+5,00 zł", compact: "+5", partial: true)), mode: .both)
        #expect(cell.badge == .partial)
        #expect(cell.accessibilityLabel.hasSuffix("incomplete"))
    }

    @Test("holiday and not-yet-closed days are spoken as such")
    func spokenStatus() {
        #expect(PerformanceCalendarModel.cell(for: F.day("2026-11-26", weekday: 4, status: .holiday), mode: .both)
            .accessibilityLabel == "Thursday 26 November, market holiday")
        #expect(PerformanceCalendarModel.cell(for: F.day("2026-11-24", weekday: 2, status: .future), mode: .both)
            .accessibilityLabel == "Tuesday 24 November, not closed yet")
    }

    @Test("switching the mode switches every cell's text")
    func modeSwitch() {
        let day = F.day(
            "2026-11-10", weekday: 2,
            stocks: F.figure("+3,00 zł", compact: "+3"),
            options: F.figure("-1,00 zł", compact: "-1", direction: .loss),
            both: F.figure("+2,00 zł", compact: "+2")
        )
        #expect(PerformanceCalendarModel.cell(for: day, mode: .stocks).text == "+3")
        #expect(PerformanceCalendarModel.cell(for: day, mode: .options).text == "-1")
        #expect(PerformanceCalendarModel.cell(for: day, mode: .both).text == "+2")
    }

    @Test("the month total follows the mode and discloses estimates")
    func monthTotal() {
        let month = DemoBook.performanceMonth
        let both = PerformanceMonthTotal.make(for: month, mode: .both)
        let stocks = PerformanceMonthTotal.make(for: month, mode: .stocks)
        #expect(both?.text == month.totals.both?.text)
        #expect(stocks?.text == month.totals.stocks?.text)
        #expect(both?.caption?.contains("estimates") == true)
        #expect(stocks?.caption?.contains("estimates") != true)
    }

    @Test("the day detail filters rows by mode, names a missing price and a model mark")
    func dayDetail() {
        let day = F.day(
            "2026-11-12", weekday: 4,
            stocks: F.figure("+3,00 zł", compact: "+3", partial: true),
            options: F.figure("+9,00 zł", compact: "+9", estimated: true),
            both: F.figure("+12,00 zł", compact: "+12", estimated: true, partial: true),
            contributors: [
                F.contributor("OPT", kind: .option, amount: F.figure("+9,00 zł", compact: "+9", estimated: true, usd: "+2,50 USD"), priced: .mark),
                F.contributor("AAA", amount: F.figure("+3,00 zł", compact: "+3")),
                F.contributor("BBB", amount: nil, priced: .missing),
            ],
            missing: ["BBB"]
        )
        let both = PerformanceDayDetail.make(for: day, mode: .both)
        #expect(both.rows.map(\.label) == ["OPT", "AAA", "BBB"])
        #expect(both.rows[0].note == "model mark")
        #expect(both.rows[0].usdText == "+2,50 USD")
        #expect(both.rows[2].note == "no closing price")
        #expect(both.rows[2].amountText == nil)
        #expect(both.captions.contains("Priced partly from an option model estimate."))
        #expect(both.captions.contains("Incomplete: no closing price for BBB."))

        let stocks = PerformanceDayDetail.make(for: day, mode: .stocks)
        #expect(stocks.rows.map(\.label) == ["AAA", "BBB"])
        let options = PerformanceDayDetail.make(for: day, mode: .options)
        #expect(options.rows.map(\.label) == ["OPT"])
        #expect(!options.captions.contains { $0.hasPrefix("Incomplete") })
    }

    @Test("a close notification picks its own day when it closed, else the newest closed day before it")
    func resolveClose() {
        let days = DemoBook.performanceMonth.days
        #expect(PerformanceSelection.resolve(requested: "2026-11-18", kind: .close, days: days) == "2026-11-18")
        // Holiday: the previous closed day.
        #expect(PerformanceSelection.resolve(requested: "2026-11-26", kind: .close, days: days) == "2026-11-20")
        // Today, still open.
        #expect(PerformanceSelection.resolve(requested: "2026-11-23", kind: .close, days: days) == "2026-11-20")
    }

    @Test("a morning notification picks the session before its own day")
    func resolveMorning() {
        let days = DemoBook.performanceMonth.days
        #expect(PerformanceSelection.resolve(requested: "2026-11-18", kind: .morning, days: days) == "2026-11-17")
        #expect(PerformanceSelection.resolve(requested: "2026-11-16", kind: .morning, days: days) == "2026-11-13")
        // Nothing earlier in the month.
        #expect(PerformanceSelection.resolve(requested: "2026-11-02", kind: .morning, days: days) == nil)
    }

    @Test("the default selection is the newest closed day with a result")
    func defaultSelection() {
        #expect(PerformanceSelection.defaultSelection(days: DemoBook.performanceMonth.days) == "2026-11-20")
        #expect(PerformanceSelection.defaultSelection(days: []) == nil)
    }

    @Test("month arithmetic steps over a year boundary")
    func monthMath() {
        #expect(PerformanceMonthMath.previous(of: "2026-01") == "2025-12")
        #expect(PerformanceMonthMath.next(of: "2025-12") == "2026-01")
        #expect(PerformanceMonthMath.monthOf(day: "2026-11-20") == "2026-11")
        #expect(PerformanceMonthMath.previous(of: "garbage") == nil)
    }

    @Test("a month with no response is titled by name, never by its raw key")
    func monthLabelFallback() {
        #expect(PerformanceCalendarModel.monthLabel("2026-10") == "October 2026")
        #expect(PerformanceCalendarModel.monthLabel("2026-01") == "January 2026")
        #expect(PerformanceCalendarModel.monthLabel("2026-13") == "2026-13")
        #expect(PerformanceCalendarModel.monthLabel("garbage") == "garbage")
    }

    @Test("the fixture's day rows add up to each day figure in the grosz")
    func fixtureAddsUp() {
        for day in DemoBook.performanceMonth.days where day.status == .session {
            for kind in [PerformanceContributorKind.stock, .option] {
                let rows = day.contributors.filter { $0.kind == kind }.compactMap { $0.figure }.compactMap { dec($0.raw) }
                guard !rows.isEmpty else { continue }
                let figure = kind == .stock ? day.stocks : day.options
                #expect(rows.reduce(0, +) == figure.flatMap { dec($0.raw) })
            }
        }
    }
}
