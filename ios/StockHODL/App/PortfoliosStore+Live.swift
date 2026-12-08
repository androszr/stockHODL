import Foundation

/// Production wiring for portfolio management.
extension PortfoliosStore {
    @MainActor
    static func live(auth: AuthStore, config: AppConfig = .current) -> PortfoliosStore {
        PortfoliosStore(
            client: PortfoliosClient(api: APIClient(config: config)),
            tokenProvider: { auth.sessionToken },
            isConnected: { Reachability.shared.isConnected }
        )
    }
}

/// Production wiring for the Holdings chart.
extension PortfolioChartStore {
    @MainActor
    static func live(auth: AuthStore, config: AppConfig = .current) -> PortfolioChartStore {
        PortfolioChartStore(
            client: PortfolioSeriesClient(api: APIClient(config: config)),
            tokenProvider: { auth.sessionToken }
        )
    }
}

/// Production wiring for the Dashboard's day line.
extension DashboardDayChartStore {
    @MainActor
    static func live(auth: AuthStore, config: AppConfig = .current) -> DashboardDayChartStore {
        DashboardDayChartStore(
            client: PortfolioSeriesClient(api: APIClient(config: config)),
            tokenProvider: { auth.sessionToken },
            isConnected: { Reachability.shared.isConnected }
        )
    }
}

/// Production wiring for the Holdings cards' day charts.
extension HoldingsDayLinesStore {
    @MainActor
    static func live(auth: AuthStore, config: AppConfig = .current) -> HoldingsDayLinesStore {
        HoldingsDayLinesStore(
            client: HoldingsDayLinesClient(api: APIClient(config: config)),
            tokenProvider: { auth.sessionToken },
            isConnected: { Reachability.shared.isConnected }
        )
    }

    /// The Options cards' second instance: the underlyings' day lines from
    /// the sibling door, cached under its own key.
    @MainActor
    static func optionsLive(auth: AuthStore, config: AppConfig = .current) -> HoldingsDayLinesStore {
        HoldingsDayLinesStore(
            client: HoldingsDayLinesClient(
                api: APIClient(config: config),
                path: HoldingsDayLinesClient.optionsPath
            ),
            cacheKey: HoldingsDayLinesStore.optionsCacheKey,
            tokenProvider: { auth.sessionToken },
            isConnected: { Reachability.shared.isConnected }
        )
    }
}
