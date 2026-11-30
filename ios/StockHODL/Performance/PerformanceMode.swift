import Foundation

/// Which holdings the Performance calendar counts. Display-only: every month
/// payload carries all three figures, so switching costs no request.
enum PerformanceMode: String, CaseIterable, Sendable {
    case stocks
    case options
    case both

    var title: String {
        switch self {
        case .stocks: "Stocks"
        case .options: "Options"
        case .both: "Both"
        }
    }

    private static let key = "performanceMode"

    /// The remembered mode; absent or unrecognised falls back to `.both`, so a
    /// value written by a future build never leaves the screen without one.
    static func remembered(in defaults: UserDefaults = .standard) -> PerformanceMode {
        guard let raw = defaults.string(forKey: key) else { return .both }
        return PerformanceMode(rawValue: raw) ?? .both
    }

    func remember(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: PerformanceMode.key)
    }
}
