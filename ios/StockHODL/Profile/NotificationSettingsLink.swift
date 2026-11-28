import Foundation

#if os(iOS)
    import UIKit
#endif

/// The URL that opens this app's notification settings in the system Settings.
///
/// One helper so the per-platform string lives in one place and is testable
/// without a view: UIKit supplies it on the iPhone; the Mac has no
/// `UIApplication`, so it names the Notifications pane directly.
enum NotificationSettingsLink {
    static var url: URL? {
        #if os(iOS)
            URL(string: UIApplication.openNotificationSettingsURLString)
        #elseif os(macOS)
            URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        #else
            nil
        #endif
    }
}
