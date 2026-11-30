import Foundation

@testable import StockHODL

/// Small hand-built months for the Performance tests. The amounts are
/// strings exactly as the server would send them; nothing is computed here.
enum PerformanceFixtures {
    static func figure(
        _ text: String,
        compact: String,
        direction: Direction = .gain,
        estimated: Bool = false,
        partial: Bool = false,
        usd: String? = nil
    ) -> PerformanceFigure {
        PerformanceFigure(
            compact: compact,
            direction: direction,
            estimated: estimated,
            partial: partial,
            raw: text,
            text: text,
            usdRaw: usd,
            usdText: usd
        )
    }

    static func contributor(
        _ label: String,
        kind: PerformanceContributorKind = .stock,
        amount: PerformanceFigure?,
        priced: PerformancePriceSource = .close
    ) -> PerformanceContributor {
        PerformanceContributor(detail: "\(label) Inc", figure: amount, key: label, kind: kind, label: label, priced: priced)
    }

    static func day(
        _ day: String,
        weekday: Int,
        status: PerformanceDayStatus = .session,
        stocks: PerformanceFigure? = nil,
        options: PerformanceFigure? = nil,
        both: PerformanceFigure? = nil,
        contributors: [PerformanceContributor] = [],
        missing: [String] = []
    ) -> PerformanceDay {
        PerformanceDay(
            both: both,
            contributors: contributors,
            day: day,
            label: "Day \(day)",
            missing: missing,
            options: options,
            status: status,
            stocks: stocks,
            weekday: weekday
        )
    }

    static func response(
        month: String,
        days: [PerformanceDay],
        earliest: String? = "2026-09",
        latest: String = "2026-11"
    ) -> PerformanceMonthResponse {
        PerformanceMonthResponse(
            days: days,
            earliestMonth: earliest,
            label: "Month \(month)",
            latestMonth: latest,
            month: month,
            totals: PerformanceTotals(
                both: figure("+10,00 zł", compact: "+10"),
                options: nil,
                stocks: figure("+10,00 zł", compact: "+10")
            ),
            tradingDays: days.count
        )
    }

    /// Three days: two closed with a result, one holiday.
    static func simpleMonth(_ month: String, earliest: String? = "2026-09", latest: String = "2026-11") -> PerformanceMonthResponse {
        response(
            month: month,
            days: [
                day("\(month)-03", weekday: 2, stocks: figure("+4,00 zł", compact: "+4"), both: figure("+4,00 zł", compact: "+4")),
                day("\(month)-04", weekday: 3, stocks: figure("+6,00 zł", compact: "+6"), both: figure("+6,00 zł", compact: "+6")),
                day("\(month)-05", weekday: 4, status: .holiday),
            ],
            earliest: earliest,
            latest: latest
        )
    }
}
