import SwiftUI

/// A titled card: the one grouped surface (`QuietGroup`) with an uppercase
/// muted title above its content. Borderless, radius `Tokens.Radius.group`,
/// so the stock page, Analytics and the Dashboard read as one card style.
struct Panel<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        QuietGroup {
            VStack(alignment: .leading, spacing: QuietDesign.Space.small) {
                Text(title)
                    .font(QuietDesign.TypeRole.label)
                    .foregroundStyle(Color(Tokens.textMuted))
                    .textCase(.uppercase)

                content
            }
        }
    }
}
