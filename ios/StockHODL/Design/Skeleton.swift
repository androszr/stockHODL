import SwiftUI

/// The pulse every loading placeholder shares, as pure functions so Reduce
/// Motion is testable without a view.
enum SkeletonPulse {
    static let duration: Double = 0.9
    /// The low point of the pulse.
    static let dimmed: Double = 0.5
    /// Where a block rests, still, when Reduce Motion is on.
    static let resting: Double = 0.75

    /// `nil` when Reduce Motion is on: no animation at all.
    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: duration).repeatForever(autoreverses: true)
    }

    static func opacity(pulsing: Bool, reduceMotion: Bool) -> Double {
        if reduceMotion { return resting }
        return pulsing ? dimmed : 1
    }
}

/// A grey placeholder shape. The one place in the app that pulses; with
/// Reduce Motion on it holds still at a dimmed opacity.
struct SkeletonBlock: View {
    var width: CGFloat?
    let height: CGFloat
    var cornerRadius: CGFloat = 8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    init(width: CGFloat? = nil, height: CGFloat, cornerRadius: CGFloat = 8) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color(Tokens.surface1))
            .frame(width: width, height: height)
            .opacity(SkeletonPulse.opacity(pulsing: pulse, reduceMotion: reduceMotion))
            .onAppear {
                guard let animation = SkeletonPulse.animation(reduceMotion: reduceMotion) else { return }
                withAnimation(animation) { pulse = true }
            }
            .accessibilityHidden(true)
    }
}
