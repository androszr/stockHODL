import SwiftUI
import Testing

@testable import StockHODL

/// The meaning-to-strength table and the "should this tap?" rules.
@Suite("Haptics")
struct HapticsTests {
    @Test("step is a selection tick")
    func step() { #expect(Haptic.step.feedback == .selection) }

    @Test("toggle is a light impact")
    func toggle() { #expect(Haptic.toggle.feedback == .impact(weight: .light)) }

    @Test("saved is the success tap")
    func saved() { #expect(Haptic.saved.feedback == .success) }

    @Test("removed is a medium impact")
    func removed() { #expect(Haptic.removed.feedback == .impact(weight: .medium)) }

    @Test("refreshed is a light impact")
    func refreshed() { #expect(Haptic.refreshed.feedback == .impact(weight: .light)) }

    @Test("scrub: first touch of a point ticks")
    func scrubFirst() { #expect(HapticRules.scrubStepped(from: nil, to: 3)) }

    @Test("scrub: resting on the same point is silent")
    func scrubSame() { #expect(!HapticRules.scrubStepped(from: 3, to: 3)) }

    @Test("scrub: lifting the finger is silent")
    func scrubLift() { #expect(!HapticRules.scrubStepped(from: 3, to: nil)) }

    @Test("scrub: moving to the next point ticks")
    func scrubNext() { #expect(HapticRules.scrubStepped(from: 3, to: 4)) }

    @Test("saved: false to true taps")
    func savedFlip() { #expect(HapticRules.saved(from: false, to: true)) }

    @Test("saved: true to false is silent")
    func savedReset() { #expect(!HapticRules.saved(from: true, to: false)) }

    @Test("saved: true to true is silent")
    func savedSame() { #expect(!HapticRules.saved(from: true, to: true)) }
}
