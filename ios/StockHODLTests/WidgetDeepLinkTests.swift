import Foundation
import Testing

@testable import StockHODL

@Suite("WidgetDeepLink")
struct WidgetDeepLinkTests {
    @Test("each target writes its host-only URL")
    func absoluteStrings() {
        #expect(WidgetDeepLink.url(.holdings).absoluteString == "stockhodl://holdings")
        #expect(WidgetDeepLink.url(.options).absoluteString == "stockhodl://options")
        #expect(WidgetDeepLink.url(.dashboard).absoluteString == "stockhodl://dashboard")
    }

    @Test("every URL is scheme plus host with no path")
    func hostOnly() {
        for target in WidgetDeepLink.Target.allCases {
            let url = WidgetDeepLink.url(target)
            #expect(url.scheme == WidgetDeepLink.scheme)
            #expect(url.host == target.rawValue)
            #expect(url.pathComponents.filter { $0 != "/" }.isEmpty)
        }
    }
}
