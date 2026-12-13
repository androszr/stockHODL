import SwiftUI

/// The one readout box every chart shows while a finger reads it: the time
/// (and "Pre-market" / "After hours" when it applies), the value, and the
/// change in money and percent. The styling is the full charts' callout as it
/// stood before the box was shared, so nothing about their look moves.
///
/// The box is a sighted affordance: the chart's own summary sentence is what
/// VoiceOver reads, so callers on the compact charts hide it from the screen
/// reader.
struct ScrubCallout: View {
    let readout: ScrubReadout
    /// An extra muted line — the OHLC bar on a candle chart.
    var extra: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(readout.time)
                // The band says "not the regular session"; this says WHICH one.
                // Shading alone is not a label.
                if let phase = readout.phase {
                    Text("· \(phase)")
                }
            }
            .font(.caption2)
            .foregroundStyle(Color(Tokens.textMuted))

            Text(readout.value)
                .font(.system(.caption, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color(Tokens.textPrimary))

            if let change = readout.change {
                Text(change)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(Color(readout.changeDirection.token))
                    .accessibilityLabel(readout.spokenChange ?? change)
            }

            if let extra {
                Text(extra)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(Color(Tokens.textMuted))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(Tokens.surface1))
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.small))
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.small)
                .stroke(Color(Tokens.borderSubtle), lineWidth: 1)
        )
    }
}

/// Press-and-hold scrubbing for a compact chart that lives inside a link or a
/// button inside a scroll view.
///
/// A short rest (`ChartScrub.holdDuration`) before the finger reads the chart:
/// a quick tap fails the hold on lift, so the enclosing button still fires; a
/// move past `holdTravel` before the rest ends fails it, so the page scrolls;
/// once the hold engages the sequence owns the touch, so lifting does not fire
/// the button. Never an immediate `DragGesture`, `.highPriorityGesture` or
/// `.simultaneousGesture` on these charts — each would take the tap that opens
/// the card.
///
/// This is the only `LongPressGesture` in the app's chart code.
private struct PressAndHoldScrub: ViewModifier {
    let chart: String
    let onChange: (CGFloat?) -> Void

    /// True for exactly as long as the hold is engaged; resets by itself when
    /// the system cancels the gesture (a scroll took the touch, a call came in).
    @GestureState private var holding = false

    func body(content: Content) -> some View {
        content
            .gesture(
                LongPressGesture(
                    minimumDuration: ChartScrub.holdDuration,
                    maximumDistance: ChartScrub.holdTravel
                )
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                .updating($holding) { value, state, _ in
                    if case .second(true, _) = value { state = true }
                }
                .onChanged { value in
                    if case .second(true, let drag?) = value {
                        onChange(drag.location.x)
                    }
                }
                .onEnded { _ in onChange(nil) }
            )
            .onChange(of: holding) { _, isHolding in
                // Once per gesture: the hold engaging is the scrub starting.
                if isHolding { Telemetry.track("chart_scrubbed", ["chart": .string(chart)]) }
                if !isHolding { onChange(nil) }
            }
    }
}

extension View {
    /// Reports the finger's x, in this view's own coordinates, while it is held
    /// down on the view, and `nil` when it lifts or the gesture is cancelled.
    /// `chart` names the chart for `chart_scrubbed`.
    func pressAndHoldScrub(chart: String = "unknown", onChange: @escaping (CGFloat?) -> Void) -> some View {
        modifier(PressAndHoldScrub(chart: chart, onChange: onChange))
    }
}
