import Foundation

/// Where a deep link lands: which tab to show and what that tab's stack holds.
///
/// One table for every kind of link, so the shell reads it instead of deciding
/// inline and the decision is testable on its own. A stock link lands on
/// Holdings, where every stock page lives. A Day report lands on the
/// Dashboard, because the report history lives there
/// (`DayReportHistorySection`) — Back from the report is the list of reports,
/// not Holdings. A bare tab link (a widget tap) shows that tab's root.
struct DeepLinkLanding: Equatable, Sendable {
    let tab: AppTab
    let path: [Route]

    static func landing(for destination: PushDeepLink.Destination) -> DeepLinkLanding {
        switch destination {
        case let .ticker(symbol):
            DeepLinkLanding(tab: .holdings, path: [.instrument(symbol)])
        case .dashboard:
            DeepLinkLanding(tab: .dashboard, path: [])
        case .holdings:
            DeepLinkLanding(tab: .holdings, path: [])
        case .options:
            DeepLinkLanding(tab: .options, path: [])
        case let .dayReport(day, kind):
            DeepLinkLanding(tab: .dashboard, path: [.dayReport(day: day, kind: kind)])
        }
    }
}
