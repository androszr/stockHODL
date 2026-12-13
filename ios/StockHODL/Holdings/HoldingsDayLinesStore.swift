import Foundation
import Observation

/// The one request behind every day-chart list: all the lines in a single
/// answer, never one request per row. The default door is the Holdings
/// stocks'; the Options cards' underlyings come from a sibling door that
/// answers the same shape, keyed by symbol.
struct HoldingsDayLinesClient: Sendable {
    static let holdingsPath = "/api/mobile/v1/series/holdings-day"
    static let optionsPath = "/api/mobile/v1/series/options-day"

    let api: APIClient
    var path: String = HoldingsDayLinesClient.holdingsPath

    func dayLines(token: String) async throws -> HoldingsDayLines {
        try await api.decode(
            HoldingsDayLines.self,
            from: APIRequest(
                path: path,
                bearerToken: token
            )
        )
    }
}

/// Day lines for the Holdings tab, and, as a second instance with its own
/// client path and cache key, for the underlying charts on the Options cards
/// (`model(for:)` is then keyed by the underlying's symbol).
///
/// A copy of `DashboardDayChartStore`'s lifecycle — cache-first, a 300 s loop,
/// scene- and radio-gated, purged at sign-out — with one addition: the card
/// models are rebuilt ONCE per payload in `apply(_:)`. `LiveStore` re-renders
/// the cards on every streamed tick, so geometry worked out in a `body` (or
/// even in `model(for:)`) would be redone per tick per card.
@MainActor
@Observable
final class HoldingsDayLinesStore {
    static let cacheKey = "holdings-day-lines"
    static let optionsCacheKey = "options-day-lines"
    static let refreshInterval: TimeInterval = 300

    private(set) var payload: HoldingsDayLines?
    private(set) var models: [String: HoldingDayChartModel] = [:]
    private(set) var stale = StaleState()
    var freshness: Freshness { stale.freshness }
    /// How many times `apply` rebuilt the models — a test seam: it moves once
    /// per payload, never per `model(for:)` call.
    private(set) var modelBuilds = 0

    private let client: HoldingsDayLinesClient
    private let cache: any PayloadCaching<HoldingsDayLines>
    private let tokenProvider: @MainActor () -> String?
    private let isConnected: @MainActor () -> Bool
    private let now: @Sendable () -> Date
    private var lastSuccess: Date?
    /// Bumped by `purge()`; a fetch that began before it is dropped on landing.
    private var generation = 0
    private var hasStarted = false
    private var isActive = true

    init(
        client: HoldingsDayLinesClient,
        cache: (any PayloadCaching<HoldingsDayLines>)? = nil,
        cacheKey: String = HoldingsDayLinesStore.cacheKey,
        tokenProvider: @escaping @MainActor () -> String?,
        isConnected: @escaping @MainActor () -> Bool = { true },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.client = client
        self.cache = cache ?? DiskCache<HoldingsDayLines>(
            key: cacheKey,
            ttl: CacheTTL.quotes
        )
        self.tokenProvider = tokenProvider
        self.isConnected = isConnected
        self.now = now
    }

    /// The card's chart, greyed when the data is old. No work beyond a lookup.
    func model(for instrumentId: String) -> HoldingDayChartModel? {
        models[instrumentId]?.withMuted(freshness.needsDisclosure)
    }

    /// Which extended sessions any drawn line carries, for the legend.
    var phases: Set<SessionMarker> {
        Set((payload?.lines ?? []).flatMap { $0.points.compactMap(\.phase) })
    }

    /// Loads, then reloads every `refreshInterval` until cancelled.
    func run() async {
        hasStarted = true
        while !Task.isCancelled {
            if isActive { await load() }
            try? await Task.sleep(for: .seconds(Self.refreshInterval))
        }
    }

    func scenePhaseChanged(toActive active: Bool) {
        isActive = active
        guard hasStarted, active else { return }
        Task { await load() }
    }

    func connectivityChanged(to connected: Bool) {
        guard hasStarted, connected != stale.isConnected else { return }
        stale.connectivityChanged(to: connected)
        guard connected else { return }
        Task { await load(force: true) }
    }

    func load(force: Bool = false) async {
        stale.connectivityChanged(to: isConnected())

        if payload == nil, let cached = cache.read() {
            apply(cached.value)
            stale.restored(from: cached.capturedAt)
        }

        if !force, let last = lastSuccess, now().timeIntervalSince(last) < Self.refreshInterval {
            return
        }

        guard let token = tokenProvider() else {
            recordFailure()
            return
        }

        let started = generation
        do {
            let fresh = try await client.dayLines(token: token)
            guard !Task.isCancelled, started == generation else { return }
            // An answer that lost its day while it holds US lines, over a
            // drawn payload, is a failed server read in disguise: keep what is
            // drawn. A book of only non-US stocks honestly has no day (every
            // line `unsupported`) and must replace the old one, or its legend
            // would describe stocks no longer held.
            if payload?.sessionDate != nil, fresh.sessionDate == nil,
               fresh.lines.contains(where: { $0.state != .unsupported }) {
                recordFailure()
                return
            }
            apply(fresh)
            let stamp = now()
            lastSuccess = stamp
            stale.succeeded(at: stamp)
            cache.write(fresh, at: stamp)
        } catch {
            guard !Task.isCancelled, started == generation else { return }
            #if DEBUG
                print("[holdings-day-lines] failed: \(error)")
            #endif
            recordFailure()
        }
    }

    private func recordFailure() {
        Telemetry.track("data_refresh_failed", ["screen": "holdings_day_lines", "error_kind": .string(Telemetry.errorKind(nil))])
        stale.connectivityChanged(to: isConnected())
        stale.failed()
    }

    /// Builds every card's model once for this payload. A failure never reaches
    /// here, so a chart already drawn stays drawn.
    private func apply(_ fresh: HoldingsDayLines) {
        modelBuilds += 1
        payload = fresh
        var built: [String: HoldingDayChartModel] = [:]
        for line in fresh.lines {
            // One crossing per line: a drawn day, or just the baseline frame
            // for a stock with no trades yet. No baseline, no frame.
            let drawable = line.state == .ok || (line.state == .noTrades && line.baselineText != nil)
            var shape: HoldingDayShape?
            if drawable, let window = fresh.window {
                shape = PlotPoints.holdingDay(line.state == .ok ? line.points : [], window: window)
            }
            if let model = HoldingDayChartModel.make(line: line, payload: fresh, shape: shape) {
                built[line.instrumentId] = model
            }
        }
        models = built
    }

    func purge() {
        generation += 1
        payload = nil
        models = [:]
        stale = StaleState()
        lastSuccess = nil
        hasStarted = false
        isActive = true
        cache.clear()
    }
}
