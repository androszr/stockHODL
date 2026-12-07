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
