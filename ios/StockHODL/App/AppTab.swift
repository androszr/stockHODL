import Foundation

/// The bottom-bar slots, in order.
///
/// There is no web shell any more, so nothing mirrors a web `NAV`: this list
/// is the phone's own. The fifth slot, Performance, is the monthly calendar of
/// closed trading days.
///
/// Transactions, dividends and settings are deliberately ABSENT: each is
/// reached from the screen it belongs to (the journal from Holdings, settings
/// from Profile).
enum AppTab: String, CaseIterable, Hashable, Sendable {
    case dashboard
    case holdings
    case options
    case watchlist
    case performance

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .holdings: "Holdings"
        case .options: "Options"
        case .watchlist: "Watchlist"
        case .performance: "Performance"
        }
    }

    /// Trading-terminal glyphs — a grid / wallet / sliders / star read as a
    /// generic app, not a book.
    var systemImage: String {
        switch self {
        case .dashboard: "chart.line.uptrend.xyaxis"
        case .holdings: "briefcase"
        case .options: "plusminus"
        case .watchlist: "binoculars"
        case .performance: "calendar"
        }
    }
}
