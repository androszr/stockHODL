import Foundation

/// The URLs a widget tap opens — `stockhodl://holdings`, `stockhodl://options`
/// and `stockhodl://dashboard`, one per destination, host only.
///
/// `PushDeepLink` (app target) is the reader of this grammar; the scheme is
/// registered by `CFBundleURLTypes` in both `ios/Config/Info.plist` and
/// `ios/Config/Info-Debug.plist`. It lives here, in the folder BOTH targets
/// compile, because the widget extension cannot see the app's own types:
/// `PushDeepLink` pulls in `DayReportKind` and the rest of the app, which an
/// extension does not build. `WidgetDeepLinkTests` pins the round trip so the
/// writer and the reader cannot drift apart.
enum WidgetDeepLink {
    /// The one Swift spelling of the app's private URL scheme.
    static let scheme = "stockhodl"

    /// The tabs a widget can name.
    enum Target: String, CaseIterable, Sendable {
        case holdings
        case options
        case dashboard
    }

    /// `scheme://<target>` — no path, no query.
    static func url(_ target: Target) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = target.rawValue
        // Scheme and host are fixed ASCII words, so this cannot fail; the
        // fallback keeps a force-unwrap out of a widget's render path.
        return components.url ?? URL(fileURLWithPath: "/")
    }
}
