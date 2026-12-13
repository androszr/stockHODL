import Foundation
import Observation

/// The Performance tab's data layer: one month at a time, cache-first.
///
/// Every month is its own payload and its own disk file. Stepping back asks
/// for that month; the mode toggle and a day tap read what is already loaded
/// and cost no request. The store never adds an amount — the server sends the
/// day figures, the contributors and the month total already summed.
@MainActor
@Observable
final class PerformanceStore {
    enum Phase: Equatable { case loading, ready, error }

    static let genericError = "Could not load your performance."

    private(set) var months: [String: PerformanceMonthResponse] = [:]
    private(set) var visibleMonth: String
    private(set) var selectedDay: String?
    private(set) var stale = StaleState()
    /// The newest month a response named as the present, and the first month
    /// the ledger has a trade in. Nil until a response says.
    private(set) var latestMonth: String?
    private(set) var earliestMonth: String?
    private(set) var hasLoadedOnce = false
    private var failedMonth: String?

    var mode: PerformanceMode {
        didSet {
            guard oldValue != mode else { return }
            mode.remember(in: defaults)
        }
    }

    var freshness: Freshness { stale.freshness }

    private let client: PerformanceClient
    private let makeCache: @Sendable (String) -> any PayloadCaching<PerformanceMonthResponse>
    private let tokenProvider: @MainActor () -> String?
    private let isConnected: @MainActor () -> Bool
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private var touchedCaches: [String: any PayloadCaching<PerformanceMonthResponse>] = [:]
    /// Bumped by `purge()`; a fetch that began before it is dropped on landing.
    private var generation = 0

    init(
        client: PerformanceClient,
        makeCache: (@Sendable (String) -> any PayloadCaching<PerformanceMonthResponse>)? = nil,
        tokenProvider: @escaping @MainActor () -> String?,
        isConnected: @escaping @MainActor () -> Bool = { true },
        defaults: UserDefaults = .standard,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.client = client
        self.makeCache = makeCache ?? { month in
            DiskCache<PerformanceMonthResponse>(key: "performance-\(month)", ttl: CacheTTL.quotes)
        }
        self.tokenProvider = tokenProvider
        self.isConnected = isConnected
        self.defaults = defaults
        self.now = now
        self.mode = PerformanceMode.remembered(in: defaults)
        self.visibleMonth = PerformanceMonthMath.currentMonth(now: now())
    }

    // MARK: - Derived state

    var current: PerformanceMonthResponse? { months[visibleMonth] }

    var phase: Phase {
        if current != nil { return .ready }
        return failedMonth == visibleMonth ? .error : .loading
    }

    /// Nothing to show a calendar for: the server answered and the ledger has
    /// no trade at all.
    var hasNoTrades: Bool { hasLoadedOnce && earliestMonth == nil }

    var canShowPrevious: Bool {
        guard let earliestMonth else { return false }
        return visibleMonth > earliestMonth
    }

    var canShowNext: Bool {
        guard let latestMonth else { return false }
        return visibleMonth < latestMonth
    }

    var weeks: [[PerformanceCell?]] {
        guard let current else { return [] }
        return PerformanceCalendarModel.weeks(for: current, mode: mode)
    }

    var monthTotal: PerformanceMonthTotal? {
        current.flatMap { PerformanceMonthTotal.make(for: $0, mode: mode) }
    }

    var selectedDetail: PerformanceDayDetail? {
        guard let selectedDay, let day = current?.days.first(where: { $0.day == selectedDay }) else { return nil }
        return PerformanceDayDetail.make(for: day, mode: mode)
    }

    // MARK: - Loading

    /// Paints the month from disk when nothing is on screen, then asks. A
    /// failure over a month already drawn leaves it drawn.
    func load() async {
        await load(month: visibleMonth)
    }

    func load(month: String) async {
        stale.connectivityChanged(to: isConnected())

        if months[month] == nil, let cached = cache(for: month).read() {
            apply(cached.value, for: month)
            stale.restored(from: cached.capturedAt)
        }

        guard let token = tokenProvider() else {
            recordFailure(month: month)
            return
        }

        let started = generation
        do {
            let fresh = try await client.load(month: month, token: token)
            guard !Task.isCancelled, started == generation else { return }
            apply(fresh, for: month)
            let stamp = now()
            stale.succeeded(at: stamp)
            cache(for: month).write(fresh, at: stamp)
        } catch {
            guard !Task.isCancelled, started == generation else { return }
            #if DEBUG
                print("[performance] failed: \(error)")
            #endif
            recordFailure(month: month)
        }
    }

    private func apply(_ response: PerformanceMonthResponse, for month: String) {
        months[month] = response
        latestMonth = response.latestMonth
        earliestMonth = response.earliestMonth
        hasLoadedOnce = true
        if failedMonth == month { failedMonth = nil }
        if month == visibleMonth { reconcileSelection() }
    }

    private func recordFailure(month: String) {
        Telemetry.track("data_refresh_failed", ["screen": "performance", "error_kind": .string(Telemetry.errorKind(nil))])
        stale.connectivityChanged(to: isConnected())
        stale.failed()
        if months[month] == nil { failedMonth = month }
    }

    private func cache(for month: String) -> any PayloadCaching<PerformanceMonthResponse> {
        if let existing = touchedCaches[month] { return existing }
        let made = makeCache(month)
        touchedCaches[month] = made
        return made
    }

    // MARK: - Moving around

    func showPrevious() async {
        guard canShowPrevious, let month = PerformanceMonthMath.previous(of: visibleMonth) else { return }
        Telemetry.track("performance_month_changed", ["direction": "previous"])
        await show(month: month)
    }

    func showNext() async {
        guard canShowNext, let month = PerformanceMonthMath.next(of: visibleMonth) else { return }
        Telemetry.track("performance_month_changed", ["direction": "next"])
        await show(month: month)
    }

    private func show(month: String) async {
        visibleMonth = month
        selectedDay = nil
        failedMonth = nil
        reconcileSelection()
        await load(month: month)
    }

    func select(day: String) {
        guard current?.days.contains(where: { $0.day == day }) == true else { return }
        selectedDay = day
    }

    /// A report notification's landing: its month, with the day it is about
    /// selected. The morning brief of a month's first session describes the
    /// last session of the month before, so one step back is tried when this
    /// month holds no such day.
    func land(day: String, kind: DayReportKind) async {
        let month = PerformanceMonthMath.monthOf(day: day)
        visibleMonth = month
        selectedDay = nil
        failedMonth = nil
        reconcileSelection()
        await load(month: month)
        guard visibleMonth == month else { return }

        if let resolved = PerformanceSelection.resolve(
            requested: day, kind: kind, days: months[month]?.days ?? []
        ) {
            selectedDay = resolved
            return
        }
        guard months[month] != nil, let earlier = PerformanceMonthMath.previous(of: month),
              earliestMonth.map({ earlier >= $0 }) ?? false else { return }
        visibleMonth = earlier
        selectedDay = nil
        await load(month: earlier)
        guard visibleMonth == earlier else { return }
        selectedDay = PerformanceSelection.resolve(requested: day, kind: kind, days: months[earlier]?.days ?? [])
            ?? selectedDay
    }

    /// Keeps the selection inside the visible month: a first load, or a step
    /// to another month, lands on its newest closed day with a result.
    private func reconcileSelection() {
        guard let days = current?.days else { return }
        if let selectedDay, days.contains(where: { $0.day == selectedDay }) { return }
        selectedDay = PerformanceSelection.defaultSelection(days: days)
    }

    // MARK: - Sign-out

    func purge() {
        generation += 1
        months = [:]
        selectedDay = nil
        latestMonth = nil
        earliestMonth = nil
        hasLoadedOnce = false
        failedMonth = nil
        stale = StaleState()
        visibleMonth = PerformanceMonthMath.currentMonth(now: now())
        for cache in touchedCaches.values { cache.clear() }
        touchedCaches = [:]
    }
}
