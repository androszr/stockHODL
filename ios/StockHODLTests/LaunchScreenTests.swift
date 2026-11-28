import Testing
import UIKit
import SwiftUI

@testable import StockHODL

/// Reads the MERGED Info.plist of the built bundle (`Bundle.main` is
/// `StockHODL.app` under `TEST_HOST`, as in `PrivacyStringsTests`). That is the
/// Debug plist; `src/lib/design/launch-plist-twins.test.ts` holds the Release
/// twin to the same dict.
@Suite("Launch screen")
struct LaunchScreenTests {
    private var launchScreen: [String: Any]? {
        Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any]
    }

    @Test("the plist names the launch image")
    func imageName() {
        #expect(launchScreen?["UIImageName"] as? String == "LaunchMark")
    }

    @Test("the plist names the launch background")
    func colorName() {
        #expect(launchScreen?["UIColorName"] as? String == "LaunchBackground")
    }

    @Test("the launch mark is in the app bundle at the hold view's width")
    @MainActor
    func markWidth() {
        let image = UIImage(named: "LaunchMark")
        #expect(image != nil)
        #expect(image?.size.width == LaunchHoldView.markWidth)
    }

    @Test("the launch background equals surface0 in dark and light", arguments: [
        UIUserInterfaceStyle.dark, UIUserInterfaceStyle.light,
    ])
    func backgroundMatchesToken(style: UIUserInterfaceStyle) {
        let launch = UIColor(named: "LaunchBackground")
        #expect(launch != nil)
        guard let launch else { return }

        let traits = UITraitCollection(userInterfaceStyle: style)
        let expected = UIColor(Color(Tokens.surface0))

        func components(_ color: UIColor) -> [CGFloat] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b, a]
        }

        let actual = components(launch)
        let wanted = components(expected)
        for index in 0..<4 {
            #expect(abs(actual[index] - wanted[index]) < 0.01)
        }
    }
}
