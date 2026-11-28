import SwiftUI
import Testing

@testable import StockHODL

@Suite("Skeleton pulse")
struct SkeletonTests {
    @Test("Reduce Motion removes the animation")
    func noAnimationWhenReduced() {
        #expect(SkeletonPulse.animation(reduceMotion: true) == nil)
    }

    @Test("without Reduce Motion the pulse animates")
    func animatesOtherwise() {
        #expect(SkeletonPulse.animation(reduceMotion: false) != nil)
    }

    @Test("Reduce Motion rests at a fixed opacity in either pulse phase")
    func restsStill() {
        #expect(SkeletonPulse.opacity(pulsing: true, reduceMotion: true) == SkeletonPulse.resting)
        #expect(SkeletonPulse.opacity(pulsing: false, reduceMotion: true) == SkeletonPulse.resting)
    }

    @Test("without Reduce Motion the pulse swings between full and dimmed")
    func pulsesBetweenFullAndDimmed() {
        #expect(SkeletonPulse.opacity(pulsing: true, reduceMotion: false) == SkeletonPulse.dimmed)
        #expect(SkeletonPulse.opacity(pulsing: false, reduceMotion: false) == 1)
    }
}
