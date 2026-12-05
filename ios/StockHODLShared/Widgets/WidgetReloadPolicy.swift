import Foundation

/// When the system should wake the widget again.
///
/// A widget does not poll. It hands WidgetKit a date and is reloaded at
/// roughly that time — WidgetKit itself still enforces its own system-wide
/// reload budget across every widget on the phone (a few dozen a day), so
/// asking for every 5 minutes (288/day) is a REQUEST, not a guarantee; the
/// system may space actual reloads out further than this.
///
/// Three branches (plans/2026-11-16-ios-widget-refresh-market-hours.md):
///
/// - A session is running (pre-market, regular, after-hours): five minutes,
///   clamped to the next New York session boundary
///   (plans/2026-09-28-watchlist-grid-extended-hours.md). The widgets switch
///   their Holdings label to "Pre"/"AH" at 04:00 and 16:00 and back at 09:30
///   and 20:00, and a reload asked for just after each boundary is what makes
///   the label change on time. That clamp is load-bearing and stays.
/// - Every session is shut and the payload names `pollingResumesAtMs` in the
///   future: wake just after it (the server's holiday calendar and its
///   04:00 early-start instant keep pre-market on time), capped at an hour so
///   a wrong instant costs at most an hour, floored at a minute.
/// - Shut with no instant: the weekday boundary rule, same cap. Shut with an
///   instant already arrived (vendor lag, an unmodelled holiday, a cached
///   payload; judged against the later of the phone's and the server's
///   clock): nobody knows, so the five-minute cadence.
///
/// `now` is passed in, never read, so this stays trivially testable.
enum WidgetReloadPolicy {
    static let fixedInterval: TimeInterval = 5 * 60
    /// The floor: never ask for a reload sooner than this, even when a
    /// boundary is closer — a reload loop at the boundary would spend the
    /// budget on identical figures.
    static let minimumInterval: TimeInterval = 60

    /// The longest the widget goes without looking while every session is
    /// shut — a stale cached instant, an unmodelled holiday or a skewed
    /// device clock can at worst cost one hour, not a weekend.
    static let closedInterval: TimeInterval = 60 * 60

    /// The next reload after a payload arrived.
    static func next(after market: LiveMarket, now: Date) -> Date {
        if PollPolicy.isActiveStatus(market.status) {
            return activeNext(now: now)
        }
        let nowMs = Int(now.timeIntervalSince1970 * 1000)
        let wake: Date
        if let resumeMs = market.pollingResumesAtMs {
            // Already arrived: the server says closed but activity has begun.
            // The server stamps `serverNowMs` after computing the status, and
            // inside the activity window it names its own clock as the
            // instant, which can sit just after the phone's pre-fetch `now`;
            // the later of the two clocks decides. A stale cached payload has
            // an old `serverNowMs`, so the phone clock still governs it.
            if resumeMs <= max(nowMs, market.serverNowMs) { return activeNext(now: now) }
            wake = Date(timeIntervalSince1970: TimeInterval(resumeMs) / 1000)
                + NYSessionBoundaries.grace
        } else {
            wake = NYSessionBoundaries.next(after: now)
        }
        return max(now.addingTimeInterval(minimumInterval),
                   min(wake, now.addingTimeInterval(closedInterval)))
    }

    private static func activeNext(now: Date) -> Date {
        let cadence = now.addingTimeInterval(fixedInterval)
        let boundary = NYSessionBoundaries.next(after: now)
        return max(now.addingTimeInterval(minimumInterval), min(cadence, boundary))
    }

    /// The next reload after a failure — no payload, so no session to follow.
    static func retry(now: Date) -> Date {
        now.addingTimeInterval(fixedInterval)
    }
}

/// The four wall-clock instants in New York at which the widget's session
/// labels change: 04:00 (pre-market opens), 09:30 (regular open), 16:00
/// (close, after hours opens) and 20:00 (after hours ends).
///
/// Resolved through a Gregorian calendar pinned to the New York zone, so a
/// daylight-saving week lands on the wall-clock hour rather than on UTC
/// arithmetic, and the device's own zone never enters into it (the
/// `NYCalendar` rule in `PlotPoints.swift`). Weekends are skipped; holidays
/// are not known here and cost one harmless reload of unchanged figures.
enum NYSessionBoundaries {
    static let zone = TimeZone(identifier: "America/New_York")!
    /// Lands the fetch just after the server's own status flip.
    static let grace: TimeInterval = 30

    private static let wallClock: [(hour: Int, minute: Int)] = [
        (4, 0), (9, 30), (16, 0), (20, 0),
    ]

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// The earliest weekday boundary strictly after `now`, plus the grace.
    static func next(after now: Date) -> Date {
        let calendar = Self.calendar
        let today = calendar.startOfDay(for: now)
        // A week ahead always contains a weekday; the loop ends far sooner.
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            // 1 = Sunday, 7 = Saturday in the Gregorian calendar.
            let weekday = calendar.component(.weekday, from: day)
            if weekday == 1 || weekday == 7 { continue }
            var components = calendar.dateComponents([.year, .month, .day], from: day)
            for (hour, minute) in wallClock {
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let instant = calendar.date(from: components), instant > now {
                    return instant.addingTimeInterval(grace)
                }
            }
        }
        // Unreachable: some weekday falls within any seven days.
        return now.addingTimeInterval(WidgetReloadPolicy.fixedInterval)
    }
}
