import Foundation
import Testing

@testable import StockHODL

private final class FakePerformanceServer: @unchecked Sendable {
    private let lock = NSLock()
    private var months: [String?] = []
    var fails = false
    var earliest: String? = "2026-09"
    var latest = "2026-11"

    var requested: [String?] { lock.withLock { months } }

    func transport() -> APIClient.Transport {
        { [self] request in
            let url = request.url!
            let month = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "month" }?.value
            let (shouldFail, earliest, latest) = lock.withLock { () -> (Bool, String?, String) in
                months.append(month)
                return (fails, self.earliest, self.latest)
            }
            if shouldFail { throw URLError(.notConnectedToInternet) }
            let body = try JSONEncoder().encode(
                PerformanceFixtures.simpleMonth(month ?? latest, earliest: earliest, latest: latest)
            )
            return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }
}

// Monday 23 November 2026.
private let november = Date(timeIntervalSince1970: 1_795_435_200)

private func freshDefaults() -> UserDefaults {
    UserDefaults(suiteName: "test.\(UUID().uuidString)") ?? .standard
}

@MainActor
private func makeStore(
    _ server: FakePerformanceServer,
    caches: FakePayloadCacheFamily<PerformanceMonthResponse> = FakePayloadCacheFamily(),
    defaults: UserDefaults = freshDefaults(),
    token: String? = "t"
) -> PerformanceStore {
    PerformanceStore(
        client: PerformanceClient(
            api: APIClient(
                config: AppConfig(baseURL: URL(string: "https://example.test")!),
                transport: server.transport()
            )
        ),
        makeCache: caches.make(),
        tokenProvider: { token },
        defaults: defaults,
        now: { november }
    )
}

@Suite("Performance store")
@MainActor
struct PerformanceStoreTests {
    @Test("the first load asks for the current New York month and selects the newest closed day")
    func firstLoad() async {
        let server = FakePerformanceServer()
        let store = makeStore(server)
        await store.load()
        #expect(server.requested == ["2026-11"])
        #expect(store.phase == .ready)
        #expect(store.selectedDay == "2026-11-04")
        #expect(store.freshness == .fresh)
        #expect(store.earliestMonth == "2026-09")
    }

    @Test("a seeded cache paints first and a failing fetch leaves it drawn and stale")
    func cacheFirst() async {
        let server = FakePerformanceServer()
        server.fails = true
        let caches = FakePayloadCacheFamily<PerformanceMonthResponse>()
        caches.cache(for: "2026-11").write(PerformanceFixtures.simpleMonth("2026-11"), at: Date(timeIntervalSince1970: 1_000))
        let store = makeStore(server, caches: caches)
        await store.load()
        #expect(store.current?.month == "2026-11")
        #expect(store.phase == .ready)
        #expect(store.freshness != .fresh)
    }

    @Test("a fetch writes its month's own cache file")
    func writesCache() async {
        let server = FakePerformanceServer()
        let caches = FakePayloadCacheFamily<PerformanceMonthResponse>()
        let store = makeStore(server, caches: caches)
        await store.load()
        #expect(caches.cache(for: "2026-11").writes == 1)
        #expect(caches.keys == ["2026-11"])
    }

    @Test("a failing transport with nothing cached is an error")
    func failureNoCache() async {
        let server = FakePerformanceServer()
        server.fails = true
        let store = makeStore(server)
        await store.load()
        #expect(store.phase == .error)
        #expect(store.current == nil)
    }

    @Test("showPrevious asks for the earlier month and stops at the first month with a trade")
    func previousStopsAtEarliest() async {
        let server = FakePerformanceServer()
        server.earliest = "2026-10"
        let store = makeStore(server)
        await store.load()
        #expect(store.canShowPrevious)
        await store.showPrevious()
        #expect(server.requested.last == "2026-10")
        #expect(store.visibleMonth == "2026-10")
        #expect(!store.canShowPrevious)
        let count = server.requested.count
        await store.showPrevious()
        #expect(server.requested.count == count)
        #expect(store.visibleMonth == "2026-10")
    }

    @Test("showNext stops at the latest month")
    func nextStopsAtLatest() async {
        let server = FakePerformanceServer()
        let store = makeStore(server)
        await store.load()
        #expect(!store.canShowNext)
        await store.showPrevious()
        #expect(store.canShowNext)
        await store.showNext()
        #expect(store.visibleMonth == "2026-11")
        let count = server.requested.count
        await store.showNext()
        #expect(server.requested.count == count)
    }

    @Test("changing the mode costs no request and is remembered")
    func modeRemembered() async {
        let server = FakePerformanceServer()
        let defaults = freshDefaults()
        let store = makeStore(server, defaults: defaults)
        await store.load()
        let count = server.requested.count
        store.mode = .options
        #expect(server.requested.count == count)
        #expect(PerformanceMode.remembered(in: defaults) == .options)
        #expect(makeStore(server, defaults: defaults).mode == .options)
    }

    @Test("an unknown remembered mode falls back to both")
    func unknownMode() {
        let defaults = freshDefaults()
        defaults.set("everything", forKey: "performanceMode")
        #expect(PerformanceMode.remembered(in: defaults) == .both)
        #expect(PerformanceMode.remembered(in: freshDefaults()) == .both)
    }

    @Test("land loads the day's month and selects the resolved day")
    func land() async {
        let server = FakePerformanceServer()
        let store = makeStore(server)
        await store.land(day: "2026-10-04", kind: .close)
        #expect(server.requested.contains("2026-10"))
        #expect(store.visibleMonth == "2026-10")
        #expect(store.selectedDay == "2026-10-04")
    }

    @Test("a morning landing selects the session before its day")
    func landMorning() async {
        let server = FakePerformanceServer()
        let store = makeStore(server)
        await store.land(day: "2026-10-04", kind: .morning)
        #expect(store.selectedDay == "2026-10-03")
    }

    @Test("a morning landing on a month's first session steps back to the earlier month")
    func landMorningAcrossMonths() async {
        let server = FakePerformanceServer()
        let store = makeStore(server)
        await store.land(day: "2026-10-03", kind: .morning)
        #expect(store.visibleMonth == "2026-09")
        #expect(store.selectedDay == "2026-09-04")
    }

    @Test("navigation still works after a month fails to load")
    func navigateAfterFailure() async {
        let server = FakePerformanceServer()
        let store = makeStore(server)
        await store.load()
        server.fails = true
        await store.showPrevious()
        #expect(store.visibleMonth == "2026-10")
        #expect(store.phase == .error)
        #expect(store.canShowNext)
        server.fails = false
        await store.showNext()
        #expect(store.visibleMonth == "2026-11")
        #expect(store.phase == .ready)
    }

    @Test("select only accepts a day of the visible month")
    func selectGuards() async {
        let store = makeStore(FakePerformanceServer())
        await store.load()
        store.select(day: "2026-11-03")
        #expect(store.selectedDay == "2026-11-03")
        store.select(day: "2026-10-03")
        #expect(store.selectedDay == "2026-11-03")
        #expect(store.selectedDetail?.title == "Day 2026-11-03")
    }

    @Test("purge drops the months, the selection and the caches")
    func purge() async {
        let server = FakePerformanceServer()
        let caches = FakePayloadCacheFamily<PerformanceMonthResponse>()
        let store = makeStore(server, caches: caches)
        await store.load()
        store.purge()
        #expect(store.months.isEmpty)
        #expect(store.selectedDay == nil)
        #expect(store.phase == .loading)
        #expect(caches.cache(for: "2026-11").clears == 1)
    }
}
