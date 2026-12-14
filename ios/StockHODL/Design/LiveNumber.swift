import SwiftUI

/// Pure rules for the live-number treatment, so a test can pin them.
enum LiveNumberRules {
    /// How long the wash stays behind a changed figure.
    static let flashDuration: Duration = .milliseconds(600)

    /// The no-value placeholder a figure shows before its first load.
    static let placeholder = "\u{2014}"

    /// Whether figures roll at all: only with Reduce Motion off. The modifier
    /// reads its transition and animation from this.
    static func rolls(reduceMotion: Bool) -> Bool {
        !reduceMotion
    }

    /// A figure animates only when its text changed and Reduce Motion is off.
    static func animates(previous: String, current: String, reduceMotion: Bool) -> Bool {
        rolls(reduceMotion: reduceMotion) && previous != current
    }

    /// The wash token, or nil. Nil on first paint, on unchanged text, under
    /// Reduce Motion, and for a missing or neutral direction.
    ///
    /// The direction is the SERVER's verdict on the figure ("it is up/down
    /// today"), never a comparison of the previous and new strings: that would
    /// mean parsing formatted money back into numbers on the one platform
    /// where that is banned. Do not "fix" it into a tick-to-tick comparison.
    static func flashToken(
        previous: String?,
        current: String,
        direction: Direction?,
        reduceMotion: Bool
    ) -> DesignToken? {
        guard rolls(reduceMotion: reduceMotion), let previous, previous != current,
            previous != placeholder, let direction
        else { return nil }
        guard direction != .neutral else { return nil }
        return direction.token
    }
}

/// Rolls a figure to its new digits and washes it briefly. Keyed on the text,
/// so a row re-rendered with the same string runs no transition. Attach to the
/// `Text` that changes, never to a container, and never to a clock.
///
/// This file is the ONLY place in the app that spells `contentTransition(`.
/// The argument-less `.numericText()` is deliberate: its `value:` overload
/// takes a `Double`, which is the money-to-float bug this app bans.
struct LiveNumberModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    let direction: Direction?
    @State private var previous: String?
    @State private var flash: DesignToken?
    @State private var clearTask: Task<Void, Never>?

    private var rolls: Bool { LiveNumberRules.rolls(reduceMotion: reduceMotion) }

    func body(content: Content) -> some View {
        content
            .contentTransition(rolls ? .numericText() : .identity)
            .animation(rolls ? .easeOut(duration: 0.25) : nil, value: text)
            .background {
                if let flash {
                    Capsule()
                        .fill(Color(flash).opacity(0.18))
                        .padding(.horizontal, -4)
                        .transition(.opacity)
                }
            }
            // The roll animates the digits only, never the figure's place on
            // screen. SwiftUI pushes a parent's move down to the leaf Text, so
            // when a tick both changes this text AND re-sorts the grid (the
            // Dashboard sorts by Value), the tile jumped unanimated while the
            // Text animated its frame from the old slot and was drawn below
            // its tile. The group resolves its position in the parent's own
            // (unanimated) transaction before the roll sees it.
            .geometryGroup()
            .onAppear { previous = text }
            .onChange(of: text) { _, new in
                let token = LiveNumberRules.flashToken(
                    previous: previous,
                    current: new,
                    direction: direction,
                    reduceMotion: reduceMotion
                )
                previous = new
                guard let token else { return }
                withAnimation(.easeOut(duration: 0.15)) { flash = token }
                // One clear timer at a time: a newer tick restarts the 600 ms
                // rather than inheriting the previous tick's expiry.
                clearTask?.cancel()
                clearTask = Task { @MainActor in
                    try? await Task.sleep(for: LiveNumberRules.flashDuration)
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.3)) { flash = nil }
                }
            }
    }
}

extension View {
    func liveNumber(_ text: String, flash: Direction? = nil) -> some View {
        modifier(LiveNumberModifier(text: text, direction: flash))
    }
}
