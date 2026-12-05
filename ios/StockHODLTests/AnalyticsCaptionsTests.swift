import Testing
@testable import StockHODL

@Suite("AnalyticsCaptions")
struct AnalyticsCaptionsTests {
    private func lines(
        inception: String? = "2024-01-15",
        excluded: [ExcludedSymbol] = [],
        skipped: Int = 0,
        partial: Int = 0
    ) -> [String] {
        let base = AnalyticsFixture.response(excluded: excluded)
        let view = AnalyticsResponse(
            benchmark: base.benchmark,
            breakdown: base.breakdown,
            concentration: base.concentration,
            excludedSymbols: base.excludedSymbols,
            inceptionDateISO: inception,
            partialDays: partial,
            scopeId: base.scopeId,
            scopes: base.scopes,
            skippedDays: skipped,
            targetDrift: base.targetDrift,
            totalGain: base.totalGain,
            totalGainDirection: base.totalGainDirection,
            totalValue: base.totalValue,
            twrrAnnualized: base.twrrAnnualized,
            twrrCumulative: base.twrrCumulative,
            xirr: base.xirr
        )
        return AnalyticsCaptions.lines(for: view)
    }

    @Test func nothingExcludedGivesTwoLines() {
        #expect(lines().count == 2)
    }

    @Test func inceptionSentenceNamesTheDate() {
        let first = lines(inception: "2024-01-15")[0]
        #expect(first.hasPrefix("Measured since your first trade on 2024-01-15."))
        #expect(first.contains("equity TRADES only"))
    }

    @Test func noTradesSentenceWhenThereIsNoInception() {
        #expect(lines(inception: nil)[0].hasPrefix("No trades recorded in this scope yet."))
    }

    @Test func unpricedSymbolsAreListedCommaJoinedAndUnhistoriedLineIsAbsent() {
        let result = lines(excluded: [
            ExcludedSymbol(reason: .noLiveQuote, symbol: "AAA"),
            ExcludedSymbol(reason: .noLiveQuote, symbol: "BBB"),
        ])
        #expect(result.count == 3)
        #expect(result[2].contains("could not be priced: AAA, BBB."))
        #expect(!result.contains { $0.contains("no price history") })
    }

    @Test func unhistoriedSymbolsGetTheirOwnLine() {
        let result = lines(excluded: [ExcludedSymbol(reason: .noPriceHistory, symbol: "COLD")])
        #expect(result.count == 3)
        #expect(result[2].contains("no price history to measure them against: COLD."))
    }

    @Test func skippedDaysSingularAndPlural() {
        #expect(lines(skipped: 1).last?.hasPrefix("On 1 day this portfolio held nothing, so that day") == true)
        #expect(lines(skipped: 3).last?.hasPrefix("On 3 days this portfolio held nothing, so those days") == true)
    }

    @Test func partialDaysSingularAndPlural() {
        #expect(lines(partial: 1).last == "1 day was summed from an incomplete set of prices.")
        #expect(lines(partial: 4).last == "4 days were summed from an incomplete set of prices.")
    }

    @Test func everythingSetGivesSixLinesInOrder() {
        let result = lines(
            excluded: [
                ExcludedSymbol(reason: .noLiveQuote, symbol: "AAA"),
                ExcludedSymbol(reason: .noPriceHistory, symbol: "COLD"),
            ],
            skipped: 2,
            partial: 1
        )
        #expect(result.count == 6)
        #expect(result[2].contains("could not be priced"))
        #expect(result[3].contains("no price history"))
        #expect(result[4].contains("2 days"))
        #expect(result[5].contains("1 day was summed"))
    }

    static func hint(excluded: [ExcludedSymbol], skipped: Int, partial: Int) -> String? {
            let base = AnalyticsFixture.response(excluded: excluded)
            return AnalyticsCaptions.exclusionHint(for: AnalyticsResponse(
                benchmark: base.benchmark, breakdown: base.breakdown, concentration: base.concentration,
                excludedSymbols: base.excludedSymbols, inceptionDateISO: base.inceptionDateISO,
                partialDays: partial, scopeId: base.scopeId, scopes: base.scopes, skippedDays: skipped,
                targetDrift: base.targetDrift, totalGain: base.totalGain,
                totalGainDirection: base.totalGainDirection, totalValue: base.totalValue,
                twrrAnnualized: base.twrrAnnualized, twrrCumulative: base.twrrCumulative, xirr: base.xirr
            ))
        }

    @Test func exclusionHintShowsOnlyWhenSomethingIsLeftOut() {
        #expect(Self.hint(excluded: [], skipped: 0, partial: 0) == nil)
        let one = [ExcludedSymbol(reason: .noLiveQuote, symbol: "AAA")]
        #expect(Self.hint(excluded: one, skipped: 0, partial: 0) == "1 holding left out")
        let two = [
            ExcludedSymbol(reason: .noLiveQuote, symbol: "AAA"),
            ExcludedSymbol(reason: .noPriceHistory, symbol: "BBB"),
        ]
        #expect(Self.hint(excluded: two, skipped: 0, partial: 0) == "2 holdings left out")
    }

    @Test func exclusionHintCoversIncompletePricesAndSkippedDays() {
        #expect(Self.hint(excluded: [], skipped: 0, partial: 0) == nil)
        #expect(Self.hint(excluded: [], skipped: 0, partial: 2) == "Some days used incomplete prices")
        #expect(Self.hint(excluded: [], skipped: 1, partial: 0) == "Some days skipped")
        let one = [ExcludedSymbol(reason: .noLiveQuote, symbol: "AAA")]
        #expect(Self.hint(excluded: one, skipped: 0, partial: 1) == "1 holding left out · some days used incomplete prices")
    }
}
