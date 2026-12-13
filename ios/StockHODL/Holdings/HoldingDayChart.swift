import SwiftUI

/// One card's day chart: a 40 pt plot and a caption line.
///
/// Takes ONLY the model — never `LiveHolding` — and is `Equatable`, used with
/// `.equatable()`, so the streamed tick that re-renders the card does not
/// redraw the chart. All geometry is unit-square fractions from the store;
/// nothing here parses or formats a number.
///
/// What it draws, back to front: the pre-market and after-hours bands, the
/// area between the line and the baseline (green above, red below — one clip
/// at the baseline, so the colour changes exactly where the line crosses),
/// the stroke, and the dashed baseline on top. Extended-hours stretches are
/// fainter. Under "differentiate without colour" the below-baseline stroke is
/// dashed, and the baseline is always drawn, so direction never depends on
/// colour alone.
///
/// Press and hold reads the line (plans/2026-12-12-press-and-hold-chart-readout.md):
/// a rule and a dot under the finger and the shared `ScrubCallout` floating just
/// above the plot, drawn as an overlay on top of the canvas so `draw` is never
/// edited. The hold is the shared `.pressAndHoldScrub`, so a quick tap still
/// opens the card and a swipe still scrolls the list.
struct HoldingDayChart: View, Equatable {
    let model: HoldingDayChartModel
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    nonisolated static func == (lhs: HoldingDayChart, rhs: HoldingDayChart) -> Bool {
        lhs.model == rhs.model
    }

    private static let plotHeight: CGFloat = 40

    var body: some View {
        VStack(alignment: .leading, spacing: QuietDesign.Space.xSmall) {
            if let shape = model.shape {
                Canvas { context, size in
                    draw(shape, in: &context, size: size)
                }
                .frame(height: Self.plotHeight)
                .overlay { HoldingDayScrubLayer(shape: shape, model: model) }
            }
            Text(model.caption)
                .font(QuietDesign.TypeRole.metadata)
                .foregroundStyle(Color(Tokens.textMuted))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.spoken)
    }

    // MARK: - Drawing

    private func draw(_ shape: HoldingDayShape, in context: inout GraphicsContext, size: CGSize) {
        let width = size.width
        let height = size.height
        let zero = shape.zeroY * height

        for band in [shape.preBand, shape.postBand].compactMap({ $0 }) {
            let rect = CGRect(
                x: band.lowerBound * width, y: 0,
                width: (band.upperBound - band.lowerBound) * width, height: height
            )
            context.fill(Path(rect), with: .color(Color(Tokens.surface2).opacity(0.7)))
        }

        if shape.points.count >= 2 {
            let scaled = shape.points.map { CGPoint(x: $0.x * width, y: $0.y * height) }
            var line = Path()
            line.addLines(scaled)
            var area = line
            area.addLine(to: CGPoint(x: scaled[scaled.count - 1].x, y: zero))
            area.addLine(to: CGPoint(x: scaled[0].x, y: zero))
            area.closeSubpath()

            var extended = Path()
            for run in shape.extendedRuns {
                extended.addRect(CGRect(
                    x: run.lowerBound * width, y: 0,
                    width: max(1, (run.upperBound - run.lowerBound) * width), height: height
                ))
            }
            var regular = Path(CGRect(x: 0, y: 0, width: width, height: height))
            regular.addPath(extended)

            let sides: [(rect: CGRect, token: DesignToken, below: Bool)] = [
                (CGRect(x: 0, y: 0, width: width, height: zero), Tokens.sparklineGain, false),
                (CGRect(x: 0, y: zero, width: width, height: height - zero), Tokens.sparklineLoss, true),
            ]
            let tiers: [(clip: Path, eoFill: Bool, strokeOpacity: Double, fillOpacity: Double)] = [
                (regular, true, 1, 0.18),
                (extended, false, 0.55, 0.09),
            ]
            for side in sides {
                let color = Color(model.muted ? Tokens.textMuted : side.token)
                let dashed = side.below && differentiateWithoutColor
                for tier in tiers {
                    context.drawLayer { layer in
                        layer.clip(to: Path(side.rect))
                        layer.clip(to: tier.clip, style: FillStyle(eoFill: tier.eoFill))
                        layer.fill(area, with: .color(color.opacity(tier.fillOpacity)))
                        layer.stroke(
                            line,
                            with: .color(color.opacity(tier.strokeOpacity)),
                            style: StrokeStyle(
                                lineWidth: 1.5, lineJoin: .round,
                                dash: dashed ? [3, 2] : []
                            )
                        )
                    }
                }
            }
        }

        var baseline = Path()
        baseline.move(to: CGPoint(x: 0, y: zero))
        baseline.addLine(to: CGPoint(x: width, y: zero))
        context.stroke(
            baseline,
            with: .color(Color(Tokens.borderStrong)),
            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
        )
    }
}

/// The press-and-hold layer over a `HoldingDayChart`'s canvas.
///
/// Its own view, NOT part of the `Equatable` chart: the hold's state lives
/// here, so the chart's `==` (model only, so a streamed tick does not redraw
/// the canvas) can never stand between a hold and the crosshair it draws.
struct HoldingDayScrubLayer: View {
    let shape: HoldingDayShape
    let model: HoldingDayChartModel
    @State private var scrubIndex: Int?
    @State private var calloutSize: CGSize = .zero

    /// The hold target, the crosshair and the floating box, all on top of the
    /// canvas. Only live with two or more samples to read.
    var body: some View {
        if shape.samples.count >= 2 {
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .pressAndHoldScrub(chart: "holding_day") { x in
                            guard let x, width > 0 else {
                                scrubIndex = nil
                                return
                            }
                            scrubIndex = HoldingDayReadout.sampleIndex(
                                atFraction: x / width, in: shape.samples
                            )
                        }

                    if let index = scrubIndex, index < shape.samples.count, index < shape.points.count {
                        let sample = shape.samples[index]
                        let point = shape.points[index]
                        crosshair(x: sample.x * width, dot: CGPoint(x: point.x * width, y: point.y * height), shape: shape, point: point, height: height)
                            .allowsHitTesting(false)

                        ScrubCallout(
                            readout: HoldingDayReadout.make(
                                sample: sample, baseline: model.baseline, currency: model.currency
                            )
                        )
                        .background(measuringCallout)
                        .offset(
                            x: ChartScrub.calloutX(
                                centeredOn: sample.x * width,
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
            // The tick: `scrubIndex` is the sample index, so a finger resting
            // on one point fires nothing.
            .haptic(.step, trigger: scrubIndex, when: HapticRules.scrubStepped)
        }
    }

    private func crosshair(
        x: CGFloat, dot: CGPoint, shape: HoldingDayShape, point: CGPoint, height: CGFloat
    ) -> some View {
        let token = point.y > shape.zeroY ? Tokens.sparklineLoss : Tokens.sparklineGain
        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: height))
            }
            .stroke(Color(Tokens.borderStrong), lineWidth: 1)
            Circle()
                .fill(Color(model.muted ? Tokens.textMuted : token))
                .frame(width: 6, height: 6)
                .offset(x: dot.x - 3, y: dot.y - 3)
        }
    }

    /// Measured rather than guessed, through `onChange` on a `GeometryReader`
    /// (a `PreferenceKey` closure is `@Sendable` and cannot assign `@State`).
    private var measuringCallout: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { calloutSize = proxy.size }
                .onChange(of: proxy.size) { _, size in calloutSize = size }
        }
    }
}
