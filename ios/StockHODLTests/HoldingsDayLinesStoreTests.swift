import Foundation
import Testing

@testable import StockHODL

private final class FakeDayLinesServer: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var urls: [URL] = []
    var fails = false
    var payload: HoldingsDayLines = LiveFixture.dayLines()

    var requestCount: Int { lock.withLock { urls.count } }

    func transport() -> APIClient.Transport {
        { [self] request in
            let url = request.url!
            let (shouldFail, body) = lock.withLock { () -> (Bool, HoldingsDayLines) in
                urls.append(url)
                return (fails, payload)
            }
            if shouldFail { throw URLError(.notConnectedToInternet) }
            return (
                try JSONEncoder().encode(body),
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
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
private final class Radio {
    var connected = true
}

@MainActor
private func makeStore(
    _ server: FakeDayLinesServer,
    cache: FakePayloadCache<HoldingsDayLines> = FakePayloadCache<HoldingsDayLines>(),
    token: String? = "t",
    clock: Clock = Clock(),
    path: String = HoldingsDayLinesClient.holdingsPath,
    isConnected: @escaping @MainActor () -> Bool = { true }
) -> HoldingsDayLinesStore {
    HoldingsDayLinesStore(
        client: HoldingsDayLinesClient(
            api: APIClient(
                config: AppConfig(baseURL: URL(string: "https://example.test")!),
                transport: server.transport()
            ),
            path: path
        ),
        cache: cache,
        tokenProvider: { token },
        isConnected: isConnected,
        now: { clock.now }
    )
}

@Suite("Holdings day lines store")
@MainActor
struct HoldingsDayLinesStoreTests {
    @Test("a seeded cache paints before the fetch, and a failing fetch keeps it")
    func cacheFirst() async {
        let server = FakeDayLinesServer()
        server.fails = true
        let cache = FakePayloadCache<HoldingsDayLines>(
            seed: LiveFixture.dayLines(), capturedAt: Date(timeIntervalSince1970: 1_000)
        )
        let store = makeStore(server, cache: cache)
        await store.load()
        #expect(store.model(for: "i-ok") != nil)
        #expect(store.freshness != .fresh)
    }

    @Test("one request per load, to the one batched path, with no query")
    func oneRequest() async {
        let server = FakeDayLinesServer()
        let store = makeStore(server)
        await store.load()
        #expect(server.requestCount == 1)
        #expect(server.urls[0].path == "/api/mobile/v1/series/holdings-day")
        #expect(URLComponents(url: server.urls[0], resolvingAgainstBaseURL: false)?.queryItems == nil)
        // Three lines in the payload, still one request.
        #expect(store.payload?.lines.count == 3)
    }

    @Test("loads dedupe inside the refresh interval; force always asks")
    func dedupe() async {
        let server = FakeDayLinesServer()
        let clock = Clock()
        let store = makeStore(server, clock: clock)
        await store.load()
        await store.load()
        #expect(server.requestCount == 1)
        clock.advance(HoldingsDayLinesStore.refreshInterval + 1)
        await store.load()
        #expect(server.requestCount == 2)
        await store.load(force: true)
        #expect(server.requestCount == 3)
    }

    @Test("a failure over a drawn payload keeps it drawn")
    func failureKeepsPayload() async {
        let server = FakeDayLinesServer()
        let store = makeStore(server)
        await store.load()
        server.fails = true
        // Two consecutive failures make the verdict; one is a blip.
        await store.load(force: true)
        await store.load(force: true)
        #expect(store.model(for: "i-ok") != nil)
        if case .stale = store.freshness {} else { Issue.record("expected stale, got \(store.freshness)") }
    }

    @Test("a sessionDate-nil payload over a drawn one keeps the drawn one and writes no cache")
    func emptyOverDrawnKept() async {
        let server = FakeDayLinesServer()
        let cache = FakePayloadCache<HoldingsDayLines>()
        let store = makeStore(server, cache: cache)
        await store.load()
        #expect(cache.writes == 1)
        let drawn = LiveFixture.dayLines()
        server.payload = HoldingsDayLines(
            delaySeconds: 900, lines: drawn.lines, live: false, sessionDate: nil, window: nil
        )
        await store.load(force: true)
        #expect(store.payload?.sessionDate == "2026-12-02")
        #expect(store.model(for: "i-ok")?.shape?.points.count == 4)
        #expect(cache.writes == 1)
        #expect(store.modelBuilds == 1)
    }

    @Test("a book left with only non-US stocks replaces the drawn day")
    func onlyUnsupportedReplacesDrawn() async {
        let server = FakeDayLinesServer()
        let cache = FakePayloadCache<HoldingsDayLines>()
        let store = makeStore(server, cache: cache)
        await store.load()
        let foreign = HoldingDayLine(
            baseline: nil, baselineText: nil, currency: nil, direction: .neutral, highPctText: nil,
            instrumentId: "i-pln", lastPctText: nil, lastPhase: nil, lowPctText: nil,
            points: [], state: .unsupported
        )
        server.payload = HoldingsDayLines(
            delaySeconds: 900, lines: [foreign], live: false, sessionDate: nil, window: nil
        )
        await store.load(force: true)
        #expect(store.payload?.sessionDate == nil)
        #expect(store.model(for: "i-ok") == nil)
        #expect(store.model(for: "i-pln") == nil)
        #expect(cache.writes == 2)
        #expect(store.freshness == .fresh)
    }

    @Test("an old copy is muted, a fresh success is not")
    func staleMutes() async {
        let server = FakeDayLinesServer()
        let cache = FakePayloadCache<HoldingsDayLines>(
            seed: LiveFixture.dayLines(), capturedAt: Date(timeIntervalSince1970: 1_000)
        )
        let store = makeStore(server, cache: cache, isConnected: { false })
        server.fails = true
        await store.load()
        #expect(store.model(for: "i-ok")?.muted == true)

        let okServer = FakeDayLinesServer()
        let fresh = makeStore(okServer)
        await fresh.load()
        #expect(fresh.model(for: "i-ok")?.muted == false)
    }

    @Test("the models: a drawn line, a baseline-only frame, and caption-only")
    func modelShapes() async {
        let server = FakeDayLinesServer()
        let store = makeStore(server)
        await store.load()
        #expect(store.model(for: "i-ok")?.shape?.points.count == 4)
        #expect(store.model(for: "i-quiet")?.shape?.points.isEmpty == true)
        #expect(store.model(for: "i-quiet")?.shape != nil)
        #expect(store.model(for: "i-nobase")?.shape == nil)
        #expect(store.model(for: "i-nobase")?.caption == "— · no previous close")
        #expect(store.model(for: "missing") == nil)
    }

    @Test("models are built once per payload, not per lookup")
    func builtOnce() async {
        let server = FakeDayLinesServer()
        let store = makeStore(server)
        await store.load()
        #expect(store.modelBuilds == 1)
        for _ in 0..<20 { _ = store.model(for: "i-ok") }
        #expect(store.modelBuilds == 1)
        await store.load(force: true)
        #expect(store.modelBuilds == 2)
    }

    @Test("phases name what the lines carry")
    func phases() async {
        let server = FakeDayLinesServer()
        let store = makeStore(server)
        await store.load()
        #expect(store.phases == [.pre, .post])
    }

    @Test("no token is a failure and asks nothing")
    func noToken() async {
        let server = FakeDayLinesServer()
        let store = makeStore(server, token: nil)
        await store.load()
        #expect(server.requestCount == 0)
        #expect(store.payload == nil)
    }

    @Test("purge clears the cache, payload and models")
    func purge() async {
        let server = FakeDayLinesServer()
        let cache = FakePayloadCache<HoldingsDayLines>()
        let store = makeStore(server, cache: cache)
        await store.load()
        store.purge()
        #expect(cache.clears == 1)
        #expect(store.payload == nil)
        #expect(store.models.isEmpty)
    }

    @Test("forwards ask nothing before the Holdings tab starts the loop")
    func forwardsIgnoredBeforeRun() async {
        let server = FakeDayLinesServer()
        let store = makeStore(server)
        store.connectivityChanged(to: false)
        store.connectivityChanged(to: true)
        store.scenePhaseChanged(toActive: false)
        store.scenePhaseChanged(toActive: true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(server.requestCount == 0)
    }

    @Test("reconnecting while started reloads at once")
    func reconnectReloads() async {
        let server = FakeDayLinesServer()
        let radio = Radio()
        let store = makeStore(server, isConnected: { radio.connected })
        let loop = Task { await store.run() }
        defer { loop.cancel() }
        // modelBuilds moves in the same main-actor step that stamps the success time,
        // so seeing it means the first load is complete (freshness starts .fresh).
        await until { server.requestCount == 1 && store.modelBuilds == 1 }

        radio.connected = false
        store.connectivityChanged(to: false)
        radio.connected = true
        store.connectivityChanged(to: true)
        await until { server.requestCount == 2 }
        #expect(server.requestCount == 2)
    }

    @Test("backgrounding asks nothing; foregrounding after the interval asks once")
    func sceneGating() async {
        let server = FakeDayLinesServer()
        let clock = Clock()
        let store = makeStore(server, clock: clock)
        let loop = Task { await store.run() }
        defer { loop.cancel() }
        // modelBuilds moves in the same main-actor step that stamps the success time,
        // so seeing it means the first load is complete (freshness starts .fresh).
        await until { server.requestCount == 1 && store.modelBuilds == 1 }

        store.scenePhaseChanged(toActive: false)
        clock.advance(HoldingsDayLinesStore.refreshInterval + 1)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(server.requestCount == 1)

        store.scenePhaseChanged(toActive: true)
        await until { server.requestCount == 2 }
        #expect(server.requestCount == 2)
    }

    @Test("the options client asks the sibling door, with no query")
    func optionsPath() async {
        let server = FakeDayLinesServer()
        server.payload = LiveFixture.dayLines(keys: ["AAPL", "MSFT", "KO"])
        let store = makeStore(server, path: HoldingsDayLinesClient.optionsPath)
        await store.load()
        #expect(server.requestCount == 1)
        #expect(server.urls[0].path == "/api/mobile/v1/series/options-day")
        #expect(URLComponents(url: server.urls[0], resolvingAgainstBaseURL: false)?.queryItems == nil)
    }

    @Test("the default client still asks the Holdings door")
    func defaultPath() async {
        let server = FakeDayLinesServer()
        let store = makeStore(server)
        await store.load()
        #expect(server.urls[0].path == "/api/mobile/v1/series/holdings-day")
    }

    @Test("the options cache key is its own")
    func cacheKeys() {
        #expect(HoldingsDayLinesStore.optionsCacheKey != HoldingsDayLinesStore.cacheKey)
    }

    @Test("a symbol-keyed payload is found by symbol and not by a uuid")
    func symbolKeyed() async {
        let server = FakeDayLinesServer()
        server.payload = LiveFixture.dayLines(keys: ["AAPL", "MSFT", "KO"])
        let store = makeStore(server, path: HoldingsDayLinesClient.optionsPath)
        await store.load()
        #expect(store.model(for: "AAPL") != nil)
        #expect(store.model(for: "11111111-1111-4111-8111-111111111111") == nil)
    }

    @Test("symbol-keyed: a dayless answer over a drawn payload is kept, an empty one replaces it")
    func symbolKeyedGuard() async {
        let server = FakeDayLinesServer()
        server.payload = LiveFixture.dayLines(keys: ["AAPL", "MSFT", "KO"])
        let store = makeStore(server, path: HoldingsDayLinesClient.optionsPath)
        await store.load()
        let drawn = server.payload
        server.payload = HoldingsDayLines(
            delaySeconds: 900, lines: drawn.lines, live: false, sessionDate: nil, window: nil
        )
        await store.load(force: true)
        #expect(store.payload?.sessionDate == "2026-12-02")
        #expect(store.model(for: "AAPL") != nil)

        server.payload = HoldingsDayLines(
            delaySeconds: 900, lines: [], live: false, sessionDate: nil, window: nil
        )
        await store.load(force: true)
        #expect(store.payload?.sessionDate == nil)
        #expect(store.model(for: "AAPL") == nil)
    }
}
