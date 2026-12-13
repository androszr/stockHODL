import SwiftUI

/// What a tap MEANS. Every surface asks for a meaning (`.step`, `.saved`) and
/// the one switch below decides the strength, so no screen can pick `.heavy`
/// on its own and every tap in the app feels like the same hand.
///
/// This file is the ONLY place in the app that spells `sensoryFeedback(`.
/// `sensoryFeedback` is iOS 17 / macOS 14 and a no-op on the Mac, so there is
/// no `#if`; the system's own "System Haptics" switch governs it.
///
/// A trigger that changes programmatically (a deleted portfolio falling back
/// to All, the 404 self-heal in `toggleWatch`) also taps once. That is one
/// light tap for a state change the user caused a moment earlier, on purpose.
enum Haptic {
    case step, toggle, saved, removed, refreshed

    var feedback: SensoryFeedback {
        switch self {
        case .step: .selection
        case .toggle: .impact(weight: .light)
        case .saved: .success
        case .removed: .impact(weight: .medium)
        case .refreshed: .impact(weight: .light)
        }
    }
}

/// The pure "should this change tap?" rules, kept out of the view layer so a
/// test can pin them.
enum HapticRules {
    /// A scrub ticks when it lands on a NEW point; resting on one point, or
    /// lifting the finger (`to == nil`), is silent.
    static func scrubStepped(from: Int?, to: Int?) -> Bool {
        to != nil && from != to
    }

    /// A save taps on the flip to true only.
    static func saved(from: Bool, to: Bool) -> Bool {
        !from && to
    }
}

extension View {
    func haptic<T: Equatable>(_ haptic: Haptic, trigger: T) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger)
    }

    func haptic<T: Equatable>(
        _ haptic: Haptic,
        trigger: T,
        when condition: @escaping (T, T) -> Bool
    ) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger, condition: condition)
    }

    /// `.refreshable` that taps once when the refresh has FINISHED.
    /// `screen` names the screen for `screen_refreshed` (analytics/events.md).
    func hapticRefreshable(
        screen: String = "unknown",
        _ action: @escaping @Sendable () async -> Void
    ) -> some View {
        modifier(HapticRefreshable(screen: screen, action: action))
    }
}

private struct HapticRefreshable: ViewModifier {
    let screen: String
    let action: @Sendable () async -> Void
    @State private var completed = 0

    func body(content: Content) -> some View {
        content
            .refreshable {
                Telemetry.track("screen_refreshed", ["screen": .string(screen)])
                await action()
                completed += 1
            }
            .haptic(.refreshed, trigger: completed)
    }
}
