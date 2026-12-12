import SwiftUI

extension EnvironmentValues {
    /// Pushes a route onto the current tab's stack. Set by `RootView` on every
    /// tab's stack; nil in tests and previews, where `CardLink` falls back to
    /// a plain `NavigationLink`.
    @Entry var openRoute: ((Route) -> Void)? = nil
}

/// A tappable card that opens a route, for a card that carries a
/// press-and-hold chart.
///
/// A `NavigationLink` label swallows the long press that `.pressAndHoldScrub`
/// waits for, so a held chart inside one never reads; a `Button` lets the
/// child's hold win, which is why the Dashboard's day line (a button) always
/// read and the Holdings and Options cards (links) did not. The push is the
/// same: by value, onto the stack `RootView` owns.
struct CardLink<Label: View>: View {
    let route: Route
    @ViewBuilder let label: Label
    @Environment(\.openRoute) private var openRoute

    var body: some View {
        if let openRoute {
            Button {
                openRoute(route)
            } label: {
                label
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: route) { label }
                .buttonStyle(.plain)
        }
    }
}
