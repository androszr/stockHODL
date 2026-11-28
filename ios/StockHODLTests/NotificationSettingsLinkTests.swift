import Foundation
import Testing

#if os(iOS)
    import UIKit
#endif

@testable import StockHODL

@Suite("NotificationSettingsLink")
struct NotificationSettingsLinkTests {
    @Test("a link exists on this platform")
    func exists() {
        #expect(NotificationSettingsLink.url != nil)
    }

    #if os(iOS)
        @Test("on the iPhone it is UIKit's notification settings URL")
        func iPhone() {
            #expect(NotificationSettingsLink.url?.absoluteString == UIApplication.openNotificationSettingsURLString)
        }
    #endif

    #if os(macOS)
        @Test("on the Mac it is a System Settings URL")
        func mac() {
            #expect(NotificationSettingsLink.url?.scheme == "x-apple.systempreferences")
        }
    #endif
}
