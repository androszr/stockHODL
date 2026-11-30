import Foundation

/// Where a deep link lands: which tab to show and what that tab's stack holds.
///
/// One table for every kind of link, so the shell reads it instead of deciding
/// inline and the decision is testable on its own. A stock link lands on
/// Holdings, where every stock page lives. A Day report lands on the
/// Performance tab on the iPhone, on that day (the morning half selects the
/// previous trading day it describes); on the Mac, which keeps the report
/// screen, it lands on the Dashboard with the report pushed. A bare tab link
/// (a widget tap) shows that tab's root.
struct DeepLinkLanding: Equatable, Sendable {
    let tab: AppTab
    let path: [Route]
    /// Set only by a Day report link on the iPhone: the day to select on the
    /// Performance tab, and which half of the day the notification was.
    var performanceDay: String? = nil
    var performanceKind: DayReportKind? = nil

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
            #if os(iOS)
                DeepLinkLanding(tab: .performance, path: [], performanceDay: day, performanceKind: kind)
            #else
                DeepLinkLanding(tab: .dashboard, path: [.dayReport(day: day, kind: kind)])
            #endif
        }
    }
}
