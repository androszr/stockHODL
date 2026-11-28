import SwiftUI

/// The Holdings screen's cache-less first load: the chip row, the summary and
/// three card-shaped placeholders. See `DashboardSkeleton` for why `isLoading`
/// is the whole condition.
struct HoldingsSkeleton: View {
    var body: some View {
        VStack(spacing: 0) {
            SkeletonBlock(height: 36)
                .padding(.horizontal, QuietDesign.Space.page)
                .padding(.vertical, QuietDesign.Space.small)
            ScrollView {
                VStack(alignment: .leading, spacing: QuietDesign.Space.medium) {
                    SkeletonSummaryGroup()
                    SkeletonBlock(width: 80, height: 20)
                    ForEach(0..<3, id: \.self) { _ in
                        SkeletonBlock(height: 92, cornerRadius: QuietDesign.Radius.group)
                    }
                }
                .padding(.horizontal, QuietDesign.Space.page)
            }
            .scrollDisabled(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading your portfolio")
    }
}
