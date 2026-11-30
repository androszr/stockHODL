import Foundation

/// `GET /api/mobile/v1/performance/month` — one month of closed trading days.
struct PerformanceClient: Sendable {
    let api: APIClient

    func load(month: String?, token: String) async throws -> PerformanceMonthResponse {
        var query: [String: String] = [:]
        if let month { query["month"] = month }
        return try await api.decode(
            PerformanceMonthResponse.self,
            from: APIRequest(path: "/api/mobile/v1/performance/month", query: query, bearerToken: token)
        )
    }
}
