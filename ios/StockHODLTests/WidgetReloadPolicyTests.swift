import Foundation
import Testing

@testable import StockHODL

/// The refresh cadence, in test form: five minutes, clamped to the next New
/// York session boundary (04:00, 09:30, 16:00, 20:00 wall clock, weekdays)
/// plus a 30 s grace, never sooner than a minute; while every session is shut,
/// the server's resume instant, capped at an hour.
@Suite("WidgetReloadPolicy")
struct WidgetReloadPolicyTests {
    private static var ny: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    /// A New York wall-clock instant.
    private func nyDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        return Self.ny.date(from: components)!
    }

    private func nyClock(_ date: Date) -> DateComponents {
        Self.ny.dateComponents([.weekday, .day, .hour, .minute, .second], from: date)
    }

    private func market(_ status: MarketStatus, now: Date, resumesAt: Date? = nil, serverNow: Date? = nil) -> LiveMarket {
        LiveMarket(
            nextTransitionAtMs: nil,
            nextTransitionKind: nil,
            pollingResumesAtMs: resumesAt.map { Int($0.timeIntervalSince1970 * 1000) },
            serverNowMs: Int((serverNow ?? now).timeIntervalSince1970 * 1000),
            status: status
        )
    }

    /// Tuesday 22 September 2026, 11:00 New York — hours from any boundary.
    private var midSession: Date { nyDate(2026, 9, 22, 11, 0) }

    @Test(
        "five minutes while a session runs and no boundary is nearer",
        arguments: [MarketStatus.marketStatusOpen, .earlyTrading, .lateTrading]
    )
    func fixedWhenNoBoundaryIsNearer(status: MarketStatus) {
        let now = midSession
        let next = WidgetReloadPolicy.next(after: market(status, now: now), now: now)
        #expect(next.timeIntervalSince(now) == WidgetReloadPolicy.fixedInterval)
        let later = nyDate(2026, 9, 22, 17, 0)
        #expect(WidgetReloadPolicy.next(after: market(.lateTrading, now: later), now: later)
            .timeIntervalSince(later) == WidgetReloadPolicy.fixedInterval)
    }

    @Test("19:58 after-hours reloads at 20:00:30")
    func afterHoursClamp() {
        let now = nyDate(2026, 9, 22, 19, 58)
        #expect(WidgetReloadPolicy.next(after: market(.lateTrading, now: now), now: now)
            == nyDate(2026, 9, 22, 20, 0, 30))
    }

    @Test("overnight far from the start waits an hour")
    func overnightFar() {
        let now = nyDate(2026, 9, 22, 22, 0)
        let resume = nyDate(2026, 9, 23, 4, 0)
        let next = WidgetReloadPolicy.next(after: market(.closed, now: now, resumesAt: resume), now: now)
        #expect(next == nyDate(2026, 9, 22, 23, 0))
        #expect(next.timeIntervalSince(now) == WidgetReloadPolicy.closedInterval)
    }

    @Test("03:30 on a trading day wakes at 04:00:30")
    func overnightNear() {
        let now = nyDate(2026, 9, 23, 3, 30)
        let resume = nyDate(2026, 9, 23, 4, 0)
        let next = WidgetReloadPolicy.next(after: market(.closed, now: now, resumesAt: resume), now: now)
        #expect(next == nyDate(2026, 9, 23, 4, 0, 30))
        #expect(next.timeIntervalSince(now) < WidgetReloadPolicy.closedInterval)
    }

    @Test("a weekend is an hour at a time, then the Monday pre-market")
    func weekend() {
        let monday = nyDate(2026, 9, 28, 4, 0)
        let saturday = nyDate(2026, 9, 26, 12, 0)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: saturday, resumesAt: monday), now: saturday)
            .timeIntervalSince(saturday) == WidgetReloadPolicy.closedInterval)
        let sunday = nyDate(2026, 9, 27, 23, 30)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: sunday, resumesAt: monday), now: sunday)
            == nyDate(2026, 9, 28, 0, 30))
        let early = nyDate(2026, 9, 28, 3, 30)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: early, resumesAt: monday), now: early)
            == nyDate(2026, 9, 28, 4, 0, 30))
    }

    @Test("closed with no instant falls back to the weekday rule, capped at an hour")
    func closedNoInstant() {
        let saturday = nyDate(2026, 9, 26, 12, 0)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: saturday), now: saturday)
            .timeIntervalSince(saturday) == WidgetReloadPolicy.closedInterval)
        let early = nyDate(2026, 9, 28, 3, 30)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: early), now: early)
            == nyDate(2026, 9, 28, 4, 0, 30))
    }

    @Test("a holiday the server knows beats the local weekday rule")
    func holiday() {
        let resume = nyDate(2026, 11, 27, 4, 0)
        let eve = nyDate(2026, 11, 25, 20, 30)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: eve, resumesAt: resume), now: eve)
            .timeIntervalSince(eve) == WidgetReloadPolicy.closedInterval)
        let holiday = nyDate(2026, 11, 26, 3, 30)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: holiday, resumesAt: resume), now: holiday)
            .timeIntervalSince(holiday) == WidgetReloadPolicy.closedInterval)
    }

    @Test("a stale resume instant keeps the five-minute cadence", arguments: [MarketStatus.closed, .unknown])
    func staleInstant(status: MarketStatus) {
        let now = midSession
        let past = now.addingTimeInterval(-3600)
        #expect(WidgetReloadPolicy.next(after: market(status, now: now, resumesAt: past), now: now)
            .timeIntervalSince(now) == WidgetReloadPolicy.fixedInterval)
    }

    @Test("a resume instant just after the phone's clock but not the server's keeps five minutes",
          arguments: [MarketStatus.closed, .unknown])
    func serverClockInstant(status: MarketStatus) {
        let now = midSession
        let resume = now.addingTimeInterval(0.4)
        let serverNow = now.addingTimeInterval(0.5)
        #expect(WidgetReloadPolicy.next(after: market(status, now: now, resumesAt: resume, serverNow: serverNow), now: now)
            .timeIntervalSince(now) == WidgetReloadPolicy.fixedInterval)
    }

    @Test("an old cached weekend payload still sleeps")
    func cachedWeekendPayload() {
        let now = nyDate(2026, 9, 26, 12, 0)
        let resume = nyDate(2026, 9, 28, 4, 0)
        let serverNow = nyDate(2026, 9, 25, 20, 0)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: now, resumesAt: resume, serverNow: serverNow), now: now)
            .timeIntervalSince(now) == WidgetReloadPolicy.closedInterval)
    }

    @Test("unknown with a future instant sleeps like closed")
    func unknownFuture() {
        let now = nyDate(2026, 9, 26, 12, 0)
        let resume = nyDate(2026, 9, 28, 4, 0)
        #expect(WidgetReloadPolicy.next(after: market(.unknown, now: now, resumesAt: resume), now: now)
            .timeIntervalSince(now) == WidgetReloadPolicy.closedInterval)
    }

    @Test("never sooner than a minute while closed")
    func closedFloor() {
        let now = nyDate(2026, 9, 23, 3, 59, 50)
        let resume = nyDate(2026, 9, 23, 4, 0)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: now, resumesAt: resume), now: now)
            .timeIntervalSince(now) == WidgetReloadPolicy.minimumInterval)
    }

    @Test("spring forward: 03:20 EDT wakes at 04:00:30")
    func springForwardClosed() {
        let now = nyDate(2026, 3, 9, 3, 20)
        let resume = nyDate(2026, 3, 9, 4, 0)
        let next = WidgetReloadPolicy.next(after: market(.closed, now: now, resumesAt: resume), now: now)
        #expect(next == nyDate(2026, 3, 9, 4, 0, 30))
        #expect(next.timeIntervalSince(now) == 2430)
    }

    @Test("fall back: closed waits real hours across the change")
    func fallBackClosed() {
        let friday = nyDate(2026, 10, 30, 20, 30)
        let resume = nyDate(2026, 11, 2, 4, 0)
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: friday, resumesAt: resume), now: friday)
            .timeIntervalSince(friday) == 3600)
        let sunday = nyDate(2026, 11, 1, 1, 30)
        let boundary = NYSessionBoundaries.next(after: sunday)
        #expect(boundary == nyDate(2026, 11, 2, 4, 0, 30))
        #expect(nyClock(boundary).day == 2)
        let monday = nyDate(2026, 11, 2, 3, 30)
        let next = WidgetReloadPolicy.next(after: market(.closed, now: monday, resumesAt: resume), now: monday)
        #expect(next == nyDate(2026, 11, 2, 4, 0, 30))
        #expect(next.timeIntervalSince(monday) == 1830)
    }

    @Test("09:27 New York on a weekday reloads at 09:30:30, not 09:32")
    func clampsToTheOpen() {
        let now = nyDate(2026, 9, 22, 9, 27)
        let next = WidgetReloadPolicy.next(after: market(.earlyTrading, now: now), now: now)
        #expect(next == nyDate(2026, 9, 22, 9, 30, 30))
        #expect(next.timeIntervalSince(now) == 210)
    }

    @Test("each of the four boundaries is honoured", arguments: [(4, 0), (9, 30), (16, 0), (20, 0)])
    func everyBoundary(hour: Int, minute: Int) {
        let boundary = nyDate(2026, 9, 23, hour, minute)
        let now = boundary.addingTimeInterval(-120)
        #expect(NYSessionBoundaries.next(after: now) == boundary.addingTimeInterval(NYSessionBoundaries.grace))
        #expect(WidgetReloadPolicy.next(after: market(.marketStatusOpen, now: now), now: now)
            == boundary.addingTimeInterval(NYSessionBoundaries.grace))
    }

    @Test("a boundary that has just passed is not asked for again")
    func strictlyAfter() {
        let now = nyDate(2026, 9, 22, 16, 0, 10)
        #expect(NYSessionBoundaries.next(after: now) == nyDate(2026, 9, 22, 20, 0, 30))
    }

    @Test("never sooner than the one-minute floor, even right before a boundary")
    func minimumFloor() {
        let now = nyDate(2026, 9, 22, 9, 29, 45)
        let next = WidgetReloadPolicy.next(after: market(.earlyTrading, now: now), now: now)
        #expect(next.timeIntervalSince(now) == WidgetReloadPolicy.minimumInterval)
    }

    @Test("Friday 21:00 New York: the next boundary is Monday 04:00:30")
    func weekendIsSkipped() {
        let friday = nyDate(2026, 9, 25, 21, 0)
        let next = NYSessionBoundaries.next(after: friday)
        #expect(next == nyDate(2026, 9, 28, 4, 0, 30))
        let clock = nyClock(next)
        #expect(clock.weekday == 2) // Monday
        // Closed with no instant: the weekday rule, capped at an hour.
        #expect(WidgetReloadPolicy.next(after: market(.closed, now: friday), now: friday)
            .timeIntervalSince(friday) == WidgetReloadPolicy.closedInterval)
    }

    @Test("across the March daylight-saving change the boundary is wall-clock, not UTC arithmetic")
    func daylightSavingWeek() {
        // US clocks spring forward on Sunday 8 March 2026. Friday 21:00 EST to
        // Monday 04:00 EDT is 55 wall-clock hours but only 54 real ones.
        let friday = nyDate(2026, 3, 6, 21, 0)
        let next = NYSessionBoundaries.next(after: friday)
        let clock = nyClock(next)
        #expect(clock.day == 9)
        #expect(clock.hour == 4)
        #expect(clock.minute == 0)
        #expect(clock.second == 30)
        #expect(next.timeIntervalSince(friday) == 54 * 3600 + 30)

        // And a weekday 09:27 in the new offset still lands on 09:30:30 local.
        let monday = nyDate(2026, 3, 9, 9, 27)
        #expect(NYSessionBoundaries.next(after: monday).timeIntervalSince(monday) == 210)
    }

    @Test("a failure retries on the fixed interval")
    func retry() {
        let now = midSession
        let next = WidgetReloadPolicy.retry(now: now)
        #expect(next.timeIntervalSince(now) == WidgetReloadPolicy.fixedInterval)
    }
}
