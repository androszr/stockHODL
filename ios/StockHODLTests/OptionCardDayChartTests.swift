import Foundation
import Testing

@testable import StockHODL

private func chartModel(state: HoldingDayLineState = .ok) -> HoldingDayChartModel? {
    let line = HoldingDayLine(
        baseline: nil, baselineText: "187,40 USD", currency: nil, direction: .neutral, highPctText: nil,
        instrumentId: "AAPL", lastPctText: nil, lastPhase: nil, lowPctText: nil,
        points: [], state: state
    )
    let payload = HoldingsDayLines(
        delaySeconds: 900, lines: [line], live: false,
        sessionDate: "2026-12-02", window: LiveFixture.dayWindow
    )
    return HoldingDayChartModel.make(line: line, payload: payload, shape: nil)
}

@Suite("Option card underlying day chart")
struct OptionCardDayChartTests {
    @Test("an unexpired list card with a model draws the chart")
    func drawn() {
        let item = LiveFixture.optionCard()
        #expect(OptionCardView.showsDayChart(item: item, variant: .card, model: chartModel()))
    }

    @Test("the contract screen's detail variant never draws it")
    func detailNever() {
        let item = LiveFixture.optionCard()
        #expect(!OptionCardView.showsDayChart(item: item, variant: .detail, model: chartModel()))
    }

    @Test("an expired contract draws nothing")
    func expiredNever() {
        let item = LiveFixture.optionCard(expired: true, daysToExpiry: 0)
        #expect(!OptionCardView.showsDayChart(item: item, variant: .card, model: chartModel()))
    }

    @Test("no model, no chart")
    func noModel() {
        let item = LiveFixture.optionCard()
        #expect(!OptionCardView.showsDayChart(item: item, variant: .card, model: nil))
    }

    @Test("a stock with no trades yet still draws its baseline frame")
    func noTradesDraws() {
        let item = LiveFixture.optionCard()
        let model = chartModel(state: .noTrades)
        #expect(model != nil)
        #expect(OptionCardView.showsDayChart(item: item, variant: .card, model: model))
    }

    @Test("the label names the underlying stock")
    func label() {
        let item = LiveFixture.optionCard(underlying: "AAPL")
        #expect(OptionCardView.underlyingDayLabel(for: item) == "AAPL · underlying")
    }
}
