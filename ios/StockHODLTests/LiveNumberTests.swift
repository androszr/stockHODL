import Testing

@testable import StockHODL

/// When a figure rolls and when it washes. The wrong answer in the Reduce
/// Motion and neutral cases is a wash that should not be there.
@Suite("Live number")
struct LiveNumberTests {
    @Test("same text does not animate")
    func sameText() {
        #expect(!LiveNumberRules.animates(previous: "1,00", current: "1,00", reduceMotion: false))
    }

    @Test("changed text animates")
    func changedText() {
        #expect(LiveNumberRules.animates(previous: "1,00", current: "1,01", reduceMotion: false))
    }

    @Test("changed text under Reduce Motion does not animate")
    func changedReduced() {
        #expect(!LiveNumberRules.animates(previous: "1,00", current: "1,01", reduceMotion: true))
    }

    @Test("first paint has no wash")
    func firstPaint() {
        #expect(LiveNumberRules.flashToken(previous: nil, current: "1", direction: .gain, reduceMotion: false) == nil)
    }

    @Test("unchanged text has no wash")
    func unchanged() {
        #expect(LiveNumberRules.flashToken(previous: "1", current: "1", direction: .gain, reduceMotion: false) == nil)
    }

    @Test("Reduce Motion has no wash")
    func reduced() {
        #expect(LiveNumberRules.flashToken(previous: "1", current: "2", direction: .gain, reduceMotion: true) == nil)
    }

    @Test("the first load replacing the placeholder has no wash")
    func placeholder() {
        #expect(LiveNumberRules.flashToken(previous: "\u{2014}", current: "1 234,00 USD", direction: .gain, reduceMotion: false) == nil)
    }

    @Test("figures roll only with Reduce Motion off")
    func rolls() {
        #expect(LiveNumberRules.rolls(reduceMotion: false))
        #expect(!LiveNumberRules.rolls(reduceMotion: true))
    }

    @Test("neutral has no wash")
    func neutral() {
        #expect(LiveNumberRules.flashToken(previous: "1", current: "2", direction: .neutral, reduceMotion: false) == nil)
    }

    @Test("missing direction has no wash")
    func noDirection() {
        #expect(LiveNumberRules.flashToken(previous: "1", current: "2", direction: nil, reduceMotion: false) == nil)
    }

    @Test("gain washes with the gain token")
    func gain() {
        #expect(LiveNumberRules.flashToken(previous: "1", current: "2", direction: .gain, reduceMotion: false) == Tokens.gain)
    }

    @Test("loss washes with the loss token")
    func loss() {
        #expect(LiveNumberRules.flashToken(previous: "1", current: "2", direction: .loss, reduceMotion: false) == Tokens.loss)
    }
}
