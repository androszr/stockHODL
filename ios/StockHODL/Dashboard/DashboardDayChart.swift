import SwiftUI

/// The compact day line under the Dashboard total.
///
/// Colour is the headline's own direction (`summary.dayChange`), handed in —
/// never derived from the line's ends, so the stroke and the "Today" figure
/// above it cannot disagree. Grey when the copy on screen is stale.
/// With nothing to draw the 56-pt frame is still reserved so the page does
/// not jump as data arrives.
///
/// Press and hold reads the line (plans/2026-12-12-press-and-hold-chart-readout.md):
/// a rule, a dot and the shared `ScrubCallout` with the total in złoty and its
/// change since the line began. The tap that opens the Holdings chart is
/// unchanged — the hold is the shared `.pressAndHoldScrub`, which a quick tap
/// never starts.
struct DashboardDayChart: View {
    let store: DashboardDayChartStore
    let direction: Direction
    var onTap: (() -> Void)? = nil

    private static let height: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var scrubIndex: Int?
    @State private var calloutSize: CGSize = .zero

    var body: some View {
        let plotted = store.state == .ready
            ? PlotPoints.map(store.points, granularity: .intraday)
            : []
        Button {
            onTap?()
        } label: {
            VStack(alignment: .leading, spacing: QuietDesign.Space.small) {
                Sparkline(
                    points: store.state == .ready ? store.points : [],
                    direction: direction,
                    height: Self.height,
                    muted: store.freshness.needsDisclosure,
                    shadesSessions: true,
                    scrubIndex: scrubIndex
                )
                .overlay { scrubLayer(plotted) }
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
        // The tick lives on the outermost view; `scrubIndex` is the point
        // index, so a finger resting on one point fires nothing.
        .haptic(.step, trigger: scrubIndex, when: HapticRules.scrubStepped)
    }

    // MARK: - Press and hold

    /// The hold target and the floating box, on top of the line. Only live
    /// with two or more points to read.
    @ViewBuilder
    private func scrubLayer(_ plotted: [PlotPoint]) -> some View {
        if plotted.count >= 2 {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .pressAndHoldScrub(chart: "dashboard_day") { x in
                            guard let x, width > 0 else {
                                scrubIndex = nil
                                return
                            }
                            scrubIndex = ChartScrub.evenIndex(atFraction: x / width, count: plotted.count)
                        }

                    if let index = scrubIndex, plotted.indices.contains(index) {
                        ScrubCallout(
                            readout: ChartScrub.readout(
                                point: plotted[index],
                                in: plotted,
                                unit: .money,
                                currency: "PLN",
                                granularity: .intraday
                            )
                        )
                        .background(measuringCallout)
                        .offset(
                            x: ChartScrub.calloutX(
                                centeredOn: width * CGFloat(index) / CGFloat(plotted.count - 1),
                                calloutWidth: calloutSize.width,
                                minX: 0,
                                maxX: width
                            ),
                            y: -calloutSize.height - 4
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    /// Measured through `onChange` on a `GeometryReader` (a `PreferenceKey`
    /// closure is `@Sendable` and cannot assign `@State`).
    private var measuringCallout: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { calloutSize = proxy.size }
                .onChange(of: proxy.size) { _, size in calloutSize = size }
        }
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
