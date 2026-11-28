import SwiftUI

/// The compact day line under the Dashboard total.
///
/// Colour is the headline's own direction (`summary.dayChange`), handed in —
/// never derived from the line's ends, so the stroke and the "Today" figure
/// above it cannot disagree. Grey when the copy on screen is stale.
/// With nothing to draw the 56-pt frame is still reserved so the page does
/// not jump as data arrives.
struct DashboardDayChart: View {
    let store: DashboardDayChartStore
    let direction: Direction
    var onTap: (() -> Void)? = nil

    private static let height: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button {
            onTap?()
        } label: {
            VStack(alignment: .leading, spacing: QuietDesign.Space.small) {
                Sparkline(
                    points: store.state == .ready ? store.points : [],
                    direction: direction,
                    height: Self.height,
                    muted: store.freshness.needsDisclosure,
                    shadesSessions: true
                )
                metadata
                    .font(QuietDesign.TypeRole.metadata)
                    .foregroundStyle(Color(Tokens.textMuted))
            }
        }
        .buttonStyle(.plain)
        .quietHitRegion()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens the Holdings chart")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap?() }
    }

    @ViewBuilder
    private var metadata: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) { metadataItems }
        } else {
            HStack(spacing: QuietDesign.Space.small) {
                metadataItems
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var metadataItems: some View {
        Text("Today")
        if !store.phases.isEmpty {
            Text("Shaded: \(phaseNames)")
        }
        StaleCaption(freshness: store.freshness)
    }

    private var phaseNames: String {
        store.phases.map { ChartLabels.phase($0).lowercased() }.sorted().joined(separator: " and ")
    }

    private var accessibilityText: String {
        let move: String
        switch direction {
        case .gain: move = "up"
        case .loss: move = "down"
        case .neutral: move = "flat"
        }
        var text = "Today's portfolio move, \(move)"
        if let stale = StaleLabel.label(for: store.freshness) { text += ". \(stale.text)" }
        return text
    }
}
