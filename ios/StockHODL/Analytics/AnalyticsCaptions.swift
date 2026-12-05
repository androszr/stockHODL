import Foundation

/// The fine print under the Analytics tiles, composed in one place so the
/// wording is testable and the screen only draws it. Up to six notes, in
/// order: the inception sentence and the methodology sentence (one
/// paragraph), the scope sentence, the symbols left out for want of a price,
/// the symbols left out of the return figures for want of history, the days
/// skipped, the days summed from incomplete prices.
nonisolated enum AnalyticsCaptions {
    static func lines(for view: AnalyticsResponse) -> [String] {
        let unpriced = view.excludedSymbols.filter { $0.reason == .noLiveQuote }.map(\.symbol)
        let unhistoried = view.excludedSymbols.filter { $0.reason == .noPriceHistory }.map(\.symbol)

        var lines = [
            inceptionLine(view)
                + " Both figures cover equity TRADES only — dividends and option positions are not included. Time-weighted returns treat money in and out as arriving at the start of the day.",
            "Switching portfolio changes which trades are measured. The rates for each portfolio do not average to the All figures — only the amounts in the breakdown below add up.",
        ]
        if !unpriced.isEmpty {
            lines.append("Left out of every figure on this screen, because they could not be priced: \(unpriced.joined(separator: ", ")).")
        }
        if !unhistoried.isEmpty {
            lines.append("Left out of the two return figures only, because there is no price history to measure them against: \(unhistoried.joined(separator: ", ")). Their value today is still counted in the priced value and in the breakdown below.")
        }
        if view.skippedDays > 0 {
            lines.append(skippedLine(view))
        }
        if view.partialDays > 0 {
            lines.append(partialLine(view))
        }
        return lines
    }

    /// A visible hint on the collapsed "About these figures" row when the
    /// figures are incomplete: holdings left out, days summed from incomplete
    /// prices, or days skipped. Nil when everything is complete.
    static func exclusionHint(for view: AnalyticsResponse) -> String? {
        var parts: [String] = []
        let count = view.excludedSymbols.count
        if count > 0 {
            parts.append(count == 1 ? "1 holding left out" : "\(count) holdings left out")
        }
        if view.partialDays > 0 {
            parts.append("some days used incomplete prices")
        }
        if view.skippedDays > 0 {
            parts.append("some days skipped")
        }
        guard let first = parts.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: " · ")
    }

    static func inceptionLine(_ view: AnalyticsResponse) -> String {
        if let iso = view.inceptionDateISO {
            "Measured since your first trade on \(iso)."
        } else {
            "No trades recorded in this scope yet."
        }
    }

    static func skippedLine(_ view: AnalyticsResponse) -> String {
        view.skippedDays == 1
            ? "On 1 day this portfolio held nothing, so that day is left out of the time-weighted return and the chain picks up again on the next day it held something."
            : "On \(view.skippedDays) days this portfolio held nothing, so those days are left out of the time-weighted return and the chain picks up again on the next day it held something."
    }

    static func partialLine(_ view: AnalyticsResponse) -> String {
        view.partialDays == 1
            ? "1 day was summed from an incomplete set of prices."
            : "\(view.partialDays) days were summed from an incomplete set of prices."
    }
}
