import Foundation
import Testing

@testable import StockHODL

private final class FakeDaySeriesServer: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var urls: [URL] = []
    var fails = false
    var points: [ChartPoint] = LiveFixture.series()

    var requestCount: Int { lock.withLock { urls.count } }

    func transport() -> APIClient.Transport {
        { [self] request in
            let url = request.url!
            let (shouldFail, points) = lock.withLock { () -> (Bool, [ChartPoint]) in
                urls.append(url)
                return (fails, self.points)
            }
            if shouldFail { throw URLError(.notConnectedToInternet) }
            let body = try JSONEncoder().encode(
                SeriesPayload(
                    anchorDate: "2021-09-21", estimatedFrom: nil, excludedSymbols: [],
                    partialDays: 0, points: points
                )
            )
            return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_760_000_000)
    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}

@MainActor
private func makeStore(
    _ server: FakeDaySeriesServer,
    cache: FakePayloadCache<SeriesPayload> = FakePayloadCache<SeriesPayload>(),
    token: String? = "t",
    clock: Clock = Clock(),
    isConnected: @escaping @MainActor () -> Bool = { true }
) -> DashboardDayChartStore {
    DashboardDayChartStore(
        client: PortfolioSeriesClient(
            api: APIClient(
                config: AppConfig(baseURL: URL(string: "https://example.test")!),
                transport: server.transport()
            )
        ),
        cache: cache,
        tokenProvider: { token },
        isConnected: isConnected,
        now: { clock.now }
    )
}

/// The radio, held by the test.
@MainActor
private final class Radio {
    var connected = true
}

private func payload(_ points: [ChartPoint]) -> SeriesPayload {
    SeriesPayload(anchorDate: "2021-09-21", estimatedFrom: nil, excludedSymbols: [], partialDays: 0, points: points)
}

/// A transport that holds its answer until released, so a test can purge
/// while a fetch is in flight.
private final class GatedServer: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false
    private(set) var started = false

    func release() {
        lock.withLock {
            released = true
            continuation?.resume()
            continuation = nil
        }
    }

    func transport() -> APIClient.Transport {
        { [self] request in
            lock.withLock { started = true }
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                let resume = lock.withLock { () -> Bool in
                    if released { return true }
                    continuation = c
                    return false
                }
                if resume { c.resume() }
            }
            let body = try JSONEncoder().encode(payload(LiveFixture.series()))
            return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }
    var hasStarted: Bool { lock.withLock { started } }
}

@Suite("Dashboard day chart store")
@MainActor
struct DashboardDayChartStoreTests {
    @Test("a seeded cache paints and reads as stale until the fetch lands")
    func paintsFromCache() async {
        let server = FakeDaySeriesServer()
        server.fails = true
        let cache = FakePayloadCache<SeriesPayload>(seed: payload(LiveFixture.series()), capturedAt: Date(timeIntervalSince1970: 1_000))
        let store = makeStore(server, cache: cache)
        await store.load()
        // Failing transport over a seeded cache keeps the drawn line.
        #expect(store.points.count == 6)
        #expect(store.freshness != .fresh)
        #expect(store.state == .ready)
    }

    @Test("a fetch writes the cache once and is fresh")
    func successWritesCache() async {
        let server = FakeDaySeriesServer()
        let cache = FakePayloadCache<SeriesPayload>()
        let store = makeStore(server, cache: cache)
        await store.load()
        #expect(cache.writes == 1)
        #expect(store.state == .ready)
        #expect(store.freshness == .fresh)
    }

    @Test("a failing transport with no cache is an error with no points")
    func failureNoCache() async {
        let server = FakeDaySeriesServer()
        server.fails = true
        let store = makeStore(server)
        await store.load()
        #expect(store.state == .error)
        #expect(store.points.isEmpty)
    }

    @Test("one point is empty, not ready")
    func onePointIsEmpty() async {
        let server = FakeDaySeriesServer()
        server.points = Array(LiveFixture.series().prefix(1))
        let store = makeStore(server)
        await store.load()
        #expect(store.state == .empty)
    }

    @Test("asks for 1D with no portfolio filter")
    func requestShape() async {
        let server = FakeDaySeriesServer()
        let store = makeStore(server)
        await store.load()
        let items = URLComponents(url: server.urls[0], resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "range" }?.value == "1D")
        #expect(!items.contains { $0.name == "portfolioId" })
    }

    @Test("loads dedupe inside the refresh interval; force always asks")
    func dedupe() async {
        let server = FakeDaySeriesServer()
        let clock = Clock()
        let store = makeStore(server, clock: clock)
        await store.load()
        await store.load()
        #expect(server.requestCount == 1)
        clock.advance(301)
        await store.load()
        #expect(server.requestCount == 2)
        await store.load(force: true)
        #expect(server.requestCount == 3)
    }

    @Test("no token is an error and asks nothing")
    func noToken() async {
        let server = FakeDaySeriesServer()
        let store = makeStore(server, token: nil)
        await store.load()
        #expect(store.state == .error)
        #expect(server.requestCount == 0)
    }

    @Test("purge clears the cache and the points")
    func purge() async {
        let server = FakeDaySeriesServer()
        let cache = FakePayloadCache<SeriesPayload>()
        let store = makeStore(server, cache: cache)
        await store.load()
        store.purge()
        #expect(cache.clears == 1)
        #expect(store.points.isEmpty)
        #expect(store.state == .loading)
    }

    @Test("phases name the tagged sessions, and are empty otherwise")
    func phases() async {
        let server = FakeDaySeriesServer()
        server.points = [
            ChartPoint(h: nil, l: nil, o: nil, p: .pre, r: nil, t: 0, v: "10"),
            ChartPoint(h: nil, l: nil, o: nil, p: nil, r: nil, t: 1, v: "11"),
            ChartPoint(h: nil, l: nil, o: nil, p: nil, r: nil, t: 2, v: "12"),
            ChartPoint(h: nil, l: nil, o: nil, p: .post, r: nil, t: 3, v: "13"),
        ]
        let store = makeStore(server)
        await store.load()
        #expect(store.phases == [.pre, .post])

        let plain = FakeDaySeriesServer()
        plain.points = (0..<4).map { ChartPoint(h: nil, l: nil, o: nil, p: nil, r: nil, t: $0, v: "1\($0)") }
        let other = makeStore(plain)
        await other.load()
        #expect(other.phases.isEmpty)
    }

    @Test("a cache seeded while the network fails stays stale")
    func failureOverSeedKeepsStale() async {
        let server = FakeDaySeriesServer()
        server.fails = true
        let cache = FakePayloadCache<SeriesPayload>(seed: payload(LiveFixture.series()))
        let store = makeStore(server, cache: cache)
        await store.load()
        await store.load(force: true)
        if case .stale = store.freshness {} else { Issue.record("expected stale, got \(store.freshness)") }
        #expect(store.points.count == 6)
    }

    @Test("a fetch in flight at purge lands nowhere")
    func purgeDuringFetch() async {
        let gate = GatedServer()
        let cache = FakePayloadCache<SeriesPayload>()
        let store = DashboardDayChartStore(
            client: PortfolioSeriesClient(
                api: APIClient(
                    config: AppConfig(baseURL: URL(string: "https://example.test")!),
                    transport: gate.transport()
                )
            ),
            cache: cache,
            tokenProvider: { "t" }
        )
        let loading = Task { await store.load() }
        while !gate.hasStarted { try? await Task.sleep(nanoseconds: 5_000_000) }
        store.purge()
        gate.release()
        await loading.value
        #expect(store.series == nil)
        #expect(store.points.isEmpty)
        #expect(cache.writes == 0)
    }

    @Test("scene and radio forwards ask nothing before the Dashboard starts the line")
    func forwardsIgnoredBeforeRun() async {
        let server = FakeDaySeriesServer()
        let store = makeStore(server)
        store.connectivityChanged(to: false)
        store.connectivityChanged(to: true)
        store.scenePhaseChanged(toActive: false)
        store.scenePhaseChanged(toActive: true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(server.requestCount == 0)
    }

    @Test("reconnecting re-asks at once, so the line is not left grey under a fresh total")
    func reconnectReasks() async {
        let server = FakeDaySeriesServer()
        let radio = Radio()
        let store = makeStore(server, isConnected: { radio.connected })
        let loop = Task { await store.run() }
        defer { loop.cancel() }
        await until { server.requestCount == 1 && store.freshness == .fresh }

        radio.connected = false
        store.connectivityChanged(to: false)
        server.fails = true
        await store.load(force: true)
        if case .disconnected = store.freshness {} else { Issue.record("expected disconnected, got \(store.freshness)") }

        server.fails = false
        radio.connected = true
        store.connectivityChanged(to: true)
        await until { server.requestCount == 3 && store.freshness == .fresh }
        #expect(server.requestCount == 3)
        #expect(store.freshness == .fresh)
    }

    @Test("returning to the foreground asks once the refresh interval has passed")
    func foregroundReasks() async {
        let server = FakeDaySeriesServer()
        let clock = Clock()
        let store = makeStore(server, clock: clock)
        let loop = Task { await store.run() }
        defer { loop.cancel() }
        await until { server.requestCount == 1 }

        store.scenePhaseChanged(toActive: false)
        store.scenePhaseChanged(toActive: true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(server.requestCount == 1)

        store.scenePhaseChanged(toActive: false)
        clock.advance(DashboardDayChartStore.refreshInterval + 1)
        store.scenePhaseChanged(toActive: true)
        await until { server.requestCount == 2 }
        #expect(server.requestCount == 2)
    }
}
