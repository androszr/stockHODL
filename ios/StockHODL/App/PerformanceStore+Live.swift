import Foundation

/// Production wiring for the Performance tab — the `MarketDetailStore+Live`
/// split: the store names nothing device-specific so a test can drive it.
extension PerformanceStore {
    @MainActor
    static func live(auth: AuthStore, config: AppConfig = .current) -> PerformanceStore {
        PerformanceStore(
            client: PerformanceClient(api: APIClient(config: config)),
            // Read through, never captured: sign-out rotates the token.
            tokenProvider: { auth.sessionToken },
            isConnected: { Reachability.shared.isConnected }
        )
    }
}
