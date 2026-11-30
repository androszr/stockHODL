import Foundation
import Testing

@testable import StockHODL

@Suite("DeepLinkLanding")
struct DeepLinkLandingTests {
    @Test("a ticker link lands on that stock under Holdings")
    func ticker() {
        let landing = DeepLinkLanding.landing(for: .ticker("AAPL"))
        #expect(landing == DeepLinkLanding(tab: .holdings, path: [.instrument("AAPL")]))
    }

    @Test("a dashboard link lands on the Dashboard root")
    func dashboard() {
        #expect(DeepLinkLanding.landing(for: .dashboard) == DeepLinkLanding(tab: .dashboard, path: []))
    }

    @Test("a holdings link lands on the Holdings root")
    func holdings() {
        #expect(DeepLinkLanding.landing(for: .holdings) == DeepLinkLanding(tab: .holdings, path: []))
    }

    @Test("an options link lands on the Options root")
    func options() {
        #expect(DeepLinkLanding.landing(for: .options) == DeepLinkLanding(tab: .options, path: []))
    }

    @Test("a Day report lands on the Performance tab with its exact day and half")
    func dayReport() {
        let landing = DeepLinkLanding.landing(for: .dayReport(day: "2026-09-19", kind: .morning))
        #expect(landing == DeepLinkLanding(
            tab: .performance,
            path: [],
            performanceDay: "2026-09-19",
            performanceKind: .morning
        ))
        #expect(landing.path.isEmpty)
        #expect(landing.tab != .holdings)
    }

    @Test("a tab link never pushes a screen and shows its own tab")
    func tabLinksPushNothing() {
        let pairs: [(PushDeepLink.Destination, AppTab)] = [
            (.dashboard, .dashboard), (.holdings, .holdings), (.options, .options),
        ]
        for (destination, tab) in pairs {
            let landing = DeepLinkLanding.landing(for: destination)
            #expect(landing.path.isEmpty)
            #expect(landing.tab == tab)
        }
    }
}
