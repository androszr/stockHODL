import CoreGraphics
import Foundation

/// What one Holdings card's day chart says and draws — pure, no SwiftUI, so the
/// words are tested without a screen.
///
/// The geometry arrives READY (`shape`, built once per payload by the store via
/// `PlotPoints.holdingDay`); the words are server-formatted strings placed
/// into sentences. "Above", "below" and "at" come from the server's
/// `direction`, never from parsing a figure or reading a sign.
struct HoldingDayChartModel: Equatable, Sendable {
    let shape: HoldingDayShape?
    let state: HoldingDayLineState
    let caption: String
    let spoken: String
    /// Stale data: every colour goes quiet. Colours stay on for a closed
    /// market's last day — only age greys the chart.
    let muted: Bool
    /// The previous official close as a decimal string, for the press-and-hold
    /// readout's amount. Never derived from `baselineText`, which is formatted.
    let baseline: String?
    /// The line's currency; "USD" when an older server sent none (a drawn
    /// line is USD-only by the server's rule).
    let currency: String

    func withMuted(_ muted: Bool) -> HoldingDayChartModel {
        HoldingDayChartModel(
            shape: shape, state: state, caption: caption, spoken: spoken, muted: muted,
            baseline: baseline, currency: currency
        )
    }

    /// Nil for `unsupported`: a non-US card shows no chart and looks as it did.
    static func make(
        line: HoldingDayLine,
        payload: HoldingsDayLines,
        shape: HoldingDayShape?
    ) -> HoldingDayChartModel? {
        guard line.state != .unsupported else { return nil }
        let caption = caption(for: line, live: payload.live)
        return HoldingDayChartModel(
            shape: shape,
            state: line.state,
            caption: caption,
            spoken: spoken(for: line, live: payload.live, caption: caption),
            muted: false,
            baseline: line.baseline,
            currency: line.currency ?? "USD"
        )
    }

    // MARK: - Words

    static func caption(for line: HoldingDayLine, live: Bool) -> String {
        switch line.state {
        case .ok:
            guard let baseline = line.baselineText else { return "—" }
            return "vs prev. close \(baseline)"
        case .noTrades:
            let head = live ? "No trades yet" : "No trades"
            guard let baseline = line.baselineText else { return head }
            return "\(head) · prev. close \(baseline)"
        case .noBaseline:
            return "— · no previous close"
        case .split:
            return live ? "— · split today" : "— · split that day"
        case .unsupported:
            return ""
        }
    }

    static func spoken(for line: HoldingDayLine, live: Bool, caption: String) -> String {
        let day = live ? "today" : "last trading day"
        guard line.state == .ok,
              let baseline = line.baselineText,
              let last = line.lastPctText else {
            return "Day chart, \(day): \(caption.replacingOccurrences(of: " · ", with: ", "))."
        }

        var sentence = "Day chart, \(day): "
        switch line.direction {
        case .gain: sentence += "\(unsigned(last)) above the previous close of \(baseline)"
        case .loss: sentence += "\(unsigned(last)) below the previous close of \(baseline)"
        case .neutral: sentence += "at the previous close of \(baseline)"
        }
        switch line.lastPhase {
        case .post: sentence += ", last trade after hours"
        case .pre: sentence += ", last trade in pre-market"
        case nil: break
        }
        if let low = line.lowPctText, let high = line.highPctText {
            sentence += "; range \(low) to \(high)"
        }
        let names = phaseNames(Set(line.points.compactMap(\.phase)))
        if !names.isEmpty {
            sentence += "; includes \(names.joined(separator: " and "))"
        }
        return sentence + "."
    }

    /// Display text only: the sign is dropped because the sentence already
    /// says above or below. Nothing here is parsed into a number.
    private static func unsigned(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: "+-−"))
    }

    private static func phaseNames(_ phases: Set<SessionMarker>) -> [String] {
        var names: [String] = []
        if phases.contains(.pre) { names.append("pre-market") }
        if phases.contains(.post) { names.append("after hours") }
        return names
    }

    /// The one line under "Positions". `todayNY` is the New York date now.
    static func legend(
        sessionDate: String,
        live: Bool,
        todayNY: String,
        phases: Set<SessionMarker>,
        title: String = "Day charts"
    ) -> String {
        var parts = [title]
        if live && sessionDate == todayNY {
            parts.append("today")
        } else {
            parts.append(dayLabel(sessionDate))
            parts.append("market closed")
        }
        let names = phaseNames(phases)
        if !names.isEmpty {
            parts.append("shaded: \(names.joined(separator: ", "))")
        }
        return parts.joined(separator: " · ")
    }

    private static func dayLabel(_ iso: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let pieces = iso.split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3,
              let date = calendar.date(
                from: DateComponents(year: pieces[0], month: pieces[1], day: pieces[2], hour: 12)
              ) else { return iso }
        var style = Date.FormatStyle(timeZone: calendar.timeZone)
            .weekday(.abbreviated).day().month(.abbreviated)
        style.locale = ChartLabels.locale
        return date.formatted(style)
    }
}
