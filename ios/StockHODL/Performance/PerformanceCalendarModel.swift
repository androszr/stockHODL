import Foundation

/// The decisions the Performance screen makes, as plain testable values: which
/// figure a cell shows, how the weeks lay out, which day a notification picks.
/// Strings and enums only — nothing here adds or compares an amount, because
/// every figure arrives from the server already summed and formatted.

// MARK: - Months

enum PerformanceMonthMath {
    /// 'YYYY-MM' of the instant in New York, the clock the server's "today"
    /// runs on.
    static func currentMonth(now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        let parts = calendar.dateComponents([.year, .month], from: now)
        return format(year: parts.year ?? 1970, month: parts.month ?? 1)
    }

    static func monthOf(day: String) -> String { String(day.prefix(7)) }

    static func previous(of month: String) -> String? { shift(month, by: -1) }
    static func next(of month: String) -> String? { shift(month, by: 1) }

    private static func shift(_ month: String, by delta: Int) -> String? {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let number = Int(parts[1]),
              (1...12).contains(number) else { return nil }
        let index = year * 12 + (number - 1) + delta
        return format(year: index / 12, month: index % 12 + 1)
    }

    private static func format(year: Int, month: Int) -> String {
        let monthText = month < 10 ? "0\(month)" : "\(month)"
        return "\(year)-\(monthText)"
    }
}

// MARK: - Figures per mode

extension PerformanceDay {
    func figure(for mode: PerformanceMode) -> PerformanceFigure? {
        switch mode {
        case .stocks: stocks
        case .options: options
        case .both: both
        }
    }
}

extension PerformanceTotals {
    func figure(for mode: PerformanceMode) -> PerformanceFigure? {
        switch mode {
        case .stocks: stocks
        case .options: options
        case .both: both
        }
    }
}

// MARK: - The grid

enum PerformanceFill: Equatable, Sendable {
    case gain
    case loss
    case none
}

enum PerformanceBadge: Equatable, Sendable {
    case none
    /// Priced partly from an option model estimate.
    case estimated
    /// A holding had no price that day.
    case partial
    case estimatedAndPartial
}

struct PerformanceCell: Equatable, Sendable, Identifiable {
    let day: String
    let dayNumber: Int
    /// The amount, a dash, or nothing. The sign is always in the text — a
    /// direction is never carried by colour alone.
    let text: String
    let direction: Direction
    let fill: PerformanceFill
    let isMuted: Bool
    let badge: PerformanceBadge
    let accessibilityLabel: String

    var id: String { day }
}

enum PerformanceCalendarModel {
    private static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"]
    private static let months = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]

    static let weekdayHeaders = ["Mon", "Tue", "Wed", "Thu", "Fri"]

    /// "2026-10" → "October 2026" — the heading for a month with no response
    /// yet (a failed or still-loading month), so the title is never the raw
    /// key. Anything unparseable is returned as given.
    static func monthLabel(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]),
              (1...12).contains(month) else { return key }
        return "\(months[month - 1]) \(year)"
    }

    /// Rows of five, Monday to Friday. A month whose first weekday is a
    /// Wednesday starts with two empty slots; the last row is padded the same
    /// way. Weekends never appear.
    static func weeks(for response: PerformanceMonthResponse, mode: PerformanceMode) -> [[PerformanceCell?]] {
        var rows: [[PerformanceCell?]] = []
        var row = [PerformanceCell?](repeating: nil, count: 5)
        var lastIndex = -1
        var rowHasContent = false
        for day in response.days {
            let index = min(max(day.weekday - 1, 0), 4)
            if index <= lastIndex {
                rows.append(row)
                row = [PerformanceCell?](repeating: nil, count: 5)
                rowHasContent = false
            }
            row[index] = cell(for: day, mode: mode)
            rowHasContent = true
            lastIndex = index
        }
        if rowHasContent { rows.append(row) }
        return rows
    }

    static func cell(for day: PerformanceDay, mode: PerformanceMode) -> PerformanceCell {
        let figure = day.status == .session ? day.figure(for: mode) : nil
        let number = Int(day.day.suffix(2)) ?? 0
        let isSession = day.status == .session

        var text = ""
        var direction = Direction.neutral
        var fill = PerformanceFill.none
        var badge = PerformanceBadge.none
        if let figure {
            direction = figure.direction
            fill = figure.direction == .gain ? .gain : (figure.direction == .loss ? .loss : .none)
            text = (figure.estimated ? "≈" : "") + figure.compact
            switch (figure.estimated, figure.partial) {
            case (true, true): badge = .estimatedAndPartial
            case (true, false): badge = .estimated
            case (false, true): badge = .partial
            case (false, false): badge = .none
            }
        } else if isSession {
            text = "—"
        }

        return PerformanceCell(
            day: day.day,
            dayNumber: number,
            text: text,
            direction: direction,
            fill: fill,
            isMuted: !isSession,
            badge: badge,
            accessibilityLabel: accessibilityLabel(for: day, number: number, figure: figure)
        )
    }

    private static func accessibilityLabel(for day: PerformanceDay, number: Int, figure: PerformanceFigure?) -> String {
        let weekday = weekdays[min(max(day.weekday - 1, 0), 4)]
        let monthIndex = (Int(day.day.dropFirst(5).prefix(2)) ?? 1) - 1
        let month = months[min(max(monthIndex, 0), 11)]
        var parts = ["\(weekday) \(number) \(month)"]
        switch day.status {
        case .holiday:
            parts.append("market holiday")
        case .performanceDayStatusOpen, .future:
            parts.append("not closed yet")
        case .session:
            if let figure {
                parts.append("\(figure.compact) złoty")
                if figure.estimated { parts.append("estimated") }
                if figure.partial { parts.append("incomplete") }
            } else {
                parts.append(day.missing.isEmpty ? "no result" : "no result, incomplete")
            }
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - The month total

struct PerformanceMonthTotal: Equatable, Sendable {
    let text: String
    let direction: Direction
    let caption: String?

    static func make(for response: PerformanceMonthResponse, mode: PerformanceMode) -> PerformanceMonthTotal? {
        guard let figure = response.totals.figure(for: mode) else { return nil }
        var notes: [String] = []
        if figure.estimated { notes.append("Includes option model estimates") }
        if figure.partial { notes.append("Some days are missing prices") }
        return PerformanceMonthTotal(
            text: figure.text,
            direction: figure.direction,
            caption: notes.isEmpty ? nil : notes.joined(separator: ". ")
        )
    }
}

// MARK: - The day's contributors

struct PerformanceContributorRow: Equatable, Sendable, Identifiable {
    let id: String
    let label: String
    let detail: String
    /// Nil when the holding had no price that day.
    let amountText: String?
    let usdText: String?
    let direction: Direction
    /// "model mark" / "no closing price" / nil.
    let note: String?
}

struct PerformanceDayDetail: Equatable, Sendable {
    let title: String
    let figureText: String?
    let direction: Direction
    let captions: [String]
    let rows: [PerformanceContributorRow]

    static func make(for day: PerformanceDay, mode: PerformanceMode) -> PerformanceDayDetail {
        let kept = day.contributors.filter { contributor in
            switch mode {
            case .stocks: contributor.kind == .stock
            case .options: contributor.kind == .option
            case .both: true
            }
        }
        let figure = day.status == .session ? day.figure(for: mode) : nil
        var captions: [String] = []
        switch day.status {
        case .holiday: captions.append("Market holiday — no result.")
        case .performanceDayStatusOpen, .future: captions.append("Not closed yet — no result.")
        case .session: break
        }
        if figure?.estimated == true {
            captions.append("Priced partly from an option model estimate.")
        }
        let missing = kept.filter { $0.priced == .missing }.map(\.label)
        if !missing.isEmpty {
            captions.append("Incomplete: no closing price for \(missing.joined(separator: ", ")).")
        }

        let rows = kept.map { contributor -> PerformanceContributorRow in
            let note: String? = switch contributor.priced {
            case .mark: "model mark"
            case .missing: "no closing price"
            case .close: nil
            }
            return PerformanceContributorRow(
                id: contributor.key,
                label: contributor.label,
                detail: contributor.detail,
                amountText: contributor.figure?.text,
                usdText: contributor.kind == .option ? contributor.figure?.usdText : nil,
                direction: contributor.figure?.direction ?? .neutral,
                note: note
            )
        }
        return PerformanceDayDetail(
            title: day.label,
            figureText: figure?.text,
            direction: figure?.direction ?? .neutral,
            captions: captions,
            rows: rows
        )
    }
}

// MARK: - Which day is selected

enum PerformanceSelection {
    /// A report notification's day, resolved to a day the calendar can show.
    /// The close report is about its own day when that day closed; otherwise
    /// the newest closed day before it. The morning brief describes the
    /// session before its own day. Nil when the month holds no such day.
    static func resolve(requested: String, kind: DayReportKind, days: [PerformanceDay]) -> String? {
        let sessions = days.filter { $0.status == .session }.map(\.day)
        if kind == .close, sessions.contains(requested) { return requested }
        return sessions.filter { $0 < requested }.max()
    }

    /// The newest closed day that has a result.
    static func defaultSelection(days: [PerformanceDay]) -> String? {
        days.filter { $0.status == .session && $0.both != nil }.map(\.day).max()
    }
}
