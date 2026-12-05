import SwiftUI

/// Layout roles shared by the app's financial screens. Colors remain generated
/// from src/styles/tokens.css; these values describe layout, never data.
enum QuietDesign {
    enum Space {
        static let xSmall: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let group: CGFloat = 16
        static let page: CGFloat = 20
        static let section: CGFloat = 24
        static let large: CGFloat = 32
    }

    /// Corner radii are generated from `src/styles/tokens.css` as
    /// `Tokens.Radius` (small 6, control 10, tile 12, group 16); there is no
    /// second copy here, and `scripts/check-design-literals.py` refuses a
    /// numeric `cornerRadius:`.
    ///
    /// Type: every role is a system text style, so it scales with Dynamic
    /// Type. A fixed point size (`.system(size:)`) is banned; the only named
    /// exceptions are a glyph that must track a tile's geometry (`TickerLogo`)
    /// and a chart glyph (`TradeMarkGlyph.size`).
    enum TypeRole {
        static let screen = Font.system(.title, weight: .bold)
        static let headline = Font.system(.largeTitle, weight: .semibold)
        static let section = Font.system(.title3, weight: .semibold)
        static let body = Font.system(.body)
        static let supporting = Font.system(.subheadline)
        static let metadata = Font.system(.footnote)
        /// Grid tiles only: the dense cells the Dashboard is scanned by.
        static let tileTitle = Font.system(.subheadline, weight: .semibold)
        static let tileFigure = Font.system(.caption, weight: .medium)
        /// Small status words and glyphs beside a figure: the Oversold badge,
        /// the BUY/SELL tag, the "via SPY" caption under a market tile.
        static let badge = Font.system(.caption2, weight: .medium)
        /// Fine print under a tile and the Analytics notes.
        static let caption = Font.system(.caption2)
        /// A card's title; `.textCase(.uppercase)` stays at the call site.
        static let label = Font.system(.caption, weight: .semibold)
        /// A row's title in Settings and similar lists.
        static let emphasis = Font.system(.subheadline, weight: .medium)
        /// A card's leading figure: Analytics tiles, the stock page's day figure.
        static let figure = Font.system(.title3, weight: .semibold)
    }
}

/// Opaque grouping without another outline around every piece of information.
struct QuietGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(QuietDesign.Space.group)
            .background(Color(Tokens.surface1), in: RoundedRectangle(cornerRadius: Tokens.Radius.group))
    }
}

struct QuietSectionHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(QuietDesign.TypeRole.section)
            .foregroundStyle(Color(Tokens.textPrimary))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The same scalable, untruncated figure can lead a summary or a stock row.
/// Amounts and units are already formatted by the server.
struct QuietFinancialValue: View {
    let text: String
    var prominent = false
    var direction: Direction?
    /// The server's day direction, for the change wash. Nil: roll, no wash.
    var flash: Direction? = nil

    var body: some View {
        Text(text)
            .font(prominent ? QuietDesign.TypeRole.headline : QuietDesign.TypeRole.body)
            .monospacedDigit()
            .foregroundStyle(Color(direction?.token ?? Tokens.textPrimary))
            .liveNumber(text, flash: flash)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(text)
    }
}

/// A named secondary figure keeps a signed value's meaning independent of color.
struct QuietLabeledFigure: View {
    let label: String
    let value: String
    var direction: Direction?

    var body: some View {
        VStack(alignment: .leading, spacing: QuietDesign.Space.xSmall) {
            Text(label)
                .font(QuietDesign.TypeRole.metadata)
                .foregroundStyle(Color(Tokens.textMuted))
            QuietFinancialValue(text: value, direction: direction)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A button's visible shape may be smaller, but its hit region never is.
struct QuietHitRegion: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

extension View {
    func quietHitRegion() -> some View { modifier(QuietHitRegion()) }
}
