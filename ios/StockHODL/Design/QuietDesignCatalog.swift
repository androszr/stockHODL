import SwiftUI

/// Local Xcode preview catalog. Every figure is synthetic and already formatted.
struct QuietDesignCatalog: View {
    @State private var range: ChartRange = .oneMonth

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: QuietDesign.Space.section) {
                Text("Quiet Precision")
                    .font(QuietDesign.TypeRole.screen)
                    .foregroundStyle(Color(Tokens.textPrimary))
                QuietGroup {
                    VStack(alignment: .leading, spacing: QuietDesign.Space.medium) {
                        Text("All portfolios · holdings")
                            .font(QuietDesign.TypeRole.supporting)
                            .foregroundStyle(Color(Tokens.textMuted))
                        QuietFinancialValue(text: "1 234 567 890,12 PLN", prominent: true)
                        QuietLabeledFigure(label: "Today", value: "+12 340,56 PLN", direction: .gain)
                        QuietLabeledFigure(label: "Total P/L", value: "−8 765,43 PLN", direction: .loss)
                        Text("Partial: figures exclude ABC")
                            .font(QuietDesign.TypeRole.metadata)
                            .foregroundStyle(Color(Tokens.textMuted))
                    }
                }
                QuietSectionHeading(title: "Titled card and small roles")
                Panel(title: "Time-weighted return") {
                    VStack(alignment: .leading, spacing: QuietDesign.Space.xSmall) {
                        Text("+12,34%")
                            .font(QuietDesign.TypeRole.figure)
                            .monospacedDigit()
                            .foregroundStyle(Color(Direction.gain.token))
                        Text("Measured since your first trade")
                            .font(QuietDesign.TypeRole.caption)
                            .foregroundStyle(Color(Tokens.textMuted))
                        Text("Settings row title")
                            .font(QuietDesign.TypeRole.emphasis)
                            .foregroundStyle(Color(Tokens.textPrimary))
                        Text("Oversold")
                            .font(QuietDesign.TypeRole.badge)
                            .foregroundStyle(Color(Tokens.loss))
                    }
                }
                QuietSectionHeading(title: "Controls")
                RangeTabs(selected: range) { range = $0 }
                    .padding(.horizontal, -QuietDesign.Space.page)
                Button("Selected action") {}
                    .font(QuietDesign.TypeRole.body)
                    .foregroundStyle(Color(Tokens.accentContrast))
                    .padding(.horizontal, QuietDesign.Space.group)
                    .quietHitRegion()
                    .background(Color(Tokens.accent), in: RoundedRectangle(cornerRadius: Tokens.Radius.control))
                QuietSectionHeading(title: "Stock row")
                TickerTile(
                    symbol: "ACME",
                    displayName: "A long example company name that should wrap",
                    price: "123 456,78 USD",
                    cachedPrice: nil,
                    dayPct: nil,
                    extended: nil,
                    unrealizedPct: "+12,34%",
                    direction: .gain
                )
                QuietSectionHeading(title: "Loading placeholders")
                HStack(spacing: QuietDesign.Space.small) {
                    SkeletonBlock(height: 76, cornerRadius: Tokens.Radius.tile)
                    SkeletonBlock(height: 76, cornerRadius: Tokens.Radius.tile)
                    SkeletonBlock(height: 76, cornerRadius: Tokens.Radius.tile)
                }
                EmptyState(title: "Nothing here yet", explanation: "A readable empty state keeps its action reachable.", showsStill: false)
                QuietSectionHeading(title: "Performance calendar")
                PerformanceGrid(
                    weeks: [[
                        nil,
                        PerformanceCell.sample(day: "2026-11-03", number: 3, text: "+1 235", fill: .gain),
                        PerformanceCell.sample(day: "2026-11-04", number: 4, text: "−420", fill: .loss),
                        PerformanceCell.sample(day: "2026-11-05", number: 5, text: "≈+80", fill: .gain),
                        PerformanceCell.sample(day: "2026-11-06", number: 6, text: "—", fill: .none),
                    ]],
                    selectedDay: "2026-11-04",
                    onSelect: { _ in }
                )
                PerformanceDaySection(detail: PerformanceDayDetail(
                    title: "Wed 4 Nov",
                    figureText: "−420,00 zł",
                    direction: .loss,
                    captions: ["Priced partly from an option model estimate."],
                    rows: [
                        PerformanceContributorRow(
                            id: "a", label: "ACME", detail: "Acme Corp", amountText: "−500,00 zł",
                            usdText: nil, direction: .loss, note: nil
                        ),
                        PerformanceContributorRow(
                            id: "b", label: "ACME 120C Dec26", detail: "1 contract", amountText: "+80,00 zł",
                            usdText: "+20,00 USD", direction: .gain, note: "model mark"
                        ),
                    ]
                ))
            }
            .padding(QuietDesign.Space.page)
        }
        .background(Color(Tokens.surface0))
    }
}

#Preview("Quiet Precision · dark") {
    QuietDesignCatalog().preferredColorScheme(.dark)
}

#Preview("Quiet Precision · light") {
    QuietDesignCatalog().preferredColorScheme(.light)
}

#Preview("Quiet Precision · accessibility") {
    QuietDesignCatalog()
        .preferredColorScheme(.dark)
        .environment(\.dynamicTypeSize, .accessibility2)
}
