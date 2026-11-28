import Foundation
import Testing

@testable import StockHODL

private final class FakePortfolioSeriesServer: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var requests: [String] = []

    func transport() -> APIClient.Transport {
        { [self] request in
            let url = request.url!
            let range = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "range" }?.value ?? ""
            lock.withLock { requests.append(range) }
            let body = try JSONEncoder().encode(
                SeriesPayload(
                    anchorDate: "2021-09-21", estimatedFrom: nil, excludedSymbols: [],
                    partialDays: 0, points: LiveFixture.series()
                )
            )
            return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }
}

@MainActor
private func makeStore(_ server: FakePortfolioSeriesServer, defaults: UserDefaults) -> PortfolioChartStore {
    PortfolioChartStore(
        client: PortfolioSeriesClient(
            api: APIClient(
                config: AppConfig(baseURL: URL(string: "https://example.test")!),
                transport: server.transport()
            )
        ),
        tokenProvider: { "t" },
        defaults: defaults
    )
}

@Suite("Portfolio chart store reveal")
@MainActor
struct PortfolioChartStoreTests {
    @Test("starts folded")
    func startsFolded() {
        let store = makeStore(FakePortfolioSeriesServer(), defaults: UserDefaults(suiteName: "pcs.\(UUID().uuidString)")!)
        #expect(store.isExpanded == false)
    }

    @Test("reveal unfolds, selects 1D and remembers it")
    func revealUnfoldsOnToday() {
        let defaults = UserDefaults(suiteName: "pcs.\(UUID().uuidString)")!
        ChartRange.fiveYear.remember(in: defaults)
        let store = makeStore(FakePortfolioSeriesServer(), defaults: defaults)
        #expect(store.range != .oneDay)

        store.reveal()

        #expect(store.isExpanded)
        #expect(store.range == .oneDay)
        #expect(defaults.string(forKey: "chart.range") == "1D")
    }

    @Test("a store already on 1D makes no second request")
    func alreadyOnToday() async {
        let server = FakePortfolioSeriesServer()
        let defaults = UserDefaults(suiteName: "pcs.\(UUID().uuidString)")!
        ChartRange.oneDay.remember(in: defaults)
        let store = makeStore(server, defaults: defaults)
        store.reveal()
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(store.isExpanded)
        #expect(server.requests.isEmpty)
    }
}
