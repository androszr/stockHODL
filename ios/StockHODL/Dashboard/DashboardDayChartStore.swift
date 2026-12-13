import Foundation
import Observation

/// Today's portfolio value line under the Dashboard total.
///
/// Its own small store rather than `PortfolioChartStore`: that one carries the
/// app-wide remembered range and the Holdings scope chips, while this line is
/// pinned to 1D for EVERY portfolio — the scope of the total it sits under.
/// It never rides on the live price feed.
///
/// Cache-first like `MarketDetailStore`: paint what is on disk, then ask. The
/// copy lives for the quotes TTL, the same shelf life as the snapshot the
/// figures above it come from; the muted stroke and `StaleCaption` are the
/// disclosure when the shape is old.
@MainActor
@Observable
final class DashboardDayChartStore {
    static let cacheKey = "portfolio-day-all"
    static let refreshInterval: TimeInterval = 300

    private(set) var series: SeriesPayload?
    private(set) var state: ChartState = .loading
    private(set) var stale = StaleState()
    var freshness: Freshness { stale.freshness }

    private let client: PortfolioSeriesClient
    private let cache: any PayloadCaching<SeriesPayload>
    private let tokenProvider: @MainActor () -> String?
    private let isConnected: @MainActor () -> Bool
    private let now: @Sendable () -> Date
    private var lastSuccess: Date?
    /// Bumped by `purge()`; a fetch that began before it is dropped on landing.
    private var generation = 0
    /// Set by `run()`. The scene and radio forwards ignore a store the
    /// Dashboard has never started, the same gate the live stores use.
    private var hasStarted = false
    /// False while the app is backgrounded: the loop keeps its cadence but
    /// asks nothing, because a backgrounded app polls nothing.
    private var isActive = true

    init(
        client: PortfolioSeriesClient,
        cache: (any PayloadCaching<SeriesPayload>)? = nil,
        tokenProvider: @escaping @MainActor () -> String?,
        isConnected: @escaping @MainActor () -> Bool = { true },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.client = client
        self.cache = cache ?? DiskCache<SeriesPayload>(
            key: DashboardDayChartStore.cacheKey,
            ttl: CacheTTL.quotes
        )
        self.tokenProvider = tokenProvider
        self.isConnected = isConnected
        self.now = now
    }

    var points: [ChartPoint] { series?.points ?? [] }

    /// Which extended sessions the line shades.
    var phases: Set<SessionMarker> {
        Set(PlotPoints.spans(PlotPoints.map(points, granularity: .intraday)).map(\.phase))
    }

    /// Loads, then reloads every `refreshInterval` until cancelled.
    func run() async {
        hasStarted = true
        while !Task.isCancelled {
            if isActive { await load() }
            try? await Task.sleep(for: .seconds(Self.refreshInterval))
        }
    }

    /// Foreground and background, forwarded by the shell beside the live
    /// stores. Coming back asks once (deduped inside the refresh interval) so
    /// the line does not wait out the loop's sleep behind a fresh total.
    func scenePhaseChanged(toActive active: Bool) {
        isActive = active
        guard hasStarted, active else { return }
        Task { await load() }
    }

    /// The radio, forwarded by the shell. Reconnecting re-asks at once, so a
    /// line greyed while offline does not stay grey under a total that has
    /// already refreshed.
    func connectivityChanged(to connected: Bool) {
        guard hasStarted, connected != stale.isConnected else { return }
        stale.connectivityChanged(to: connected)
        guard connected else { return }
        Task { await load(force: true) }
    }

    func load(force: Bool = false) async {
        stale.connectivityChanged(to: isConnected())

        if series == nil, let cached = cache.read() {
            apply(cached.value)
            stale.restored(from: cached.capturedAt)
        }

        if !force, let last = lastSuccess, now().timeIntervalSince(last) < Self.refreshInterval {
            return
        }

        guard let token = tokenProvider() else {
            apply(nil)
            recordFailure()
            return
        }

        let started = generation
        do {
            let fresh = try await client.series(range: .oneDay, portfolioId: nil, token: token)
            guard !Task.isCancelled, started == generation else { return }
            apply(fresh)
            let stamp = now()
            lastSuccess = stamp
            stale.succeeded(at: stamp)
            cache.write(fresh, at: stamp)
        } catch {
            guard !Task.isCancelled, started == generation else { return }
            #if DEBUG
                print("[dashboard-day-chart] failed: \(error)")
            #endif
            apply(nil)
            recordFailure()
        }
    }

    private func recordFailure() {
        Telemetry.track("data_refresh_failed", ["screen": "dashboard_day_chart", "error_kind": .string(Telemetry.errorKind(nil))])
        stale.connectivityChanged(to: isConnected())
        stale.failed()
    }

    /// A failure over a line that is already drawn leaves it drawn.
    private func apply(_ fresh: SeriesPayload?) {
        guard let fresh else {
            if series == nil { state = .error }
            return
        }
        series = fresh
        state = fresh.points.count >= 2 ? .ready : .empty
    }

    func purge() {
        generation += 1
        series = nil
        state = .loading
        stale = StaleState()
        lastSuccess = nil
        hasStarted = false
        isActive = true
        cache.clear()
    }
}
