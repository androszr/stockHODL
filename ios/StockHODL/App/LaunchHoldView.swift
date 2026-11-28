import SwiftUI

/// The launch screen, continued. `UILaunchScreen` (Info.plist) draws the bull
/// mark on the app's background before the process exists; this view draws the
/// same mark on the same background while the stored session is checked, so
/// the two read as one unbroken frame instead of a blank flash.
///
/// `markWidth` equals the point width of the `LaunchMark` imageset the launch
/// screen uses (`LaunchScreenTests` pins it). The background is
/// `Tokens.surface0`; the launch screen's `LaunchBackground` colorset is
/// generated from the same token.
struct LaunchHoldView: View {
    static let markWidth: CGFloat = 96

    var body: some View {
        ZStack {
            Color(Tokens.surface0)
            BullMark().frame(width: LaunchHoldView.markWidth)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("StockHODL is starting")
    }
}
