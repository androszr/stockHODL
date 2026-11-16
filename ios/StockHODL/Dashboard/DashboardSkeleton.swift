import SwiftUI

/// The Dashboard's cache-less first load: the summary, the Holdings heading and
/// the tile grid drawn as grey shapes. `LiveStore.isLoading` is false the
/// instant any snapshot paints, so this never covers figures the user has.
struct DashboardSkeleton: View {
    let isAccessibilitySize: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: QuietDesign.Space.medium) {
                SkeletonSummaryGroup()
                SkeletonBlock(width: 90, height: 20)
                LazyVGrid(
                    columns: TileGrid.columns(isAccessibilitySize: isAccessibilitySize),
                    spacing: QuietDesign.Space.small
                ) {
                    ForEach(0..<8, id: \.self) { _ in
                        SkeletonBlock(height: 96, cornerRadius: QuietDesign.Radius.tile)
                    }
                }
            }
            .padding(.horizontal, QuietDesign.Space.page)
            .padding(.top, QuietDesign.Space.small)
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading your portfolio")
    }
}

/// The summary box's outline, shared by the Dashboard and Holdings skeletons:
/// a title line, the headline figure and two label/figure pairs.
struct SkeletonSummaryGroup: View {
    var body: some View {
        // No `QuietGroup`: its surface is the blocks' own colour, which would
        // hide them.
        VStack(alignment: .leading, spacing: QuietDesign.Space.medium) {
                SkeletonBlock(width: 140, height: 14)
                SkeletonBlock(width: 200, height: 34)
                HStack {
                    SkeletonBlock(width: 60, height: 14)
                    Spacer(minLength: QuietDesign.Space.small)
                    SkeletonBlock(width: 110, height: 14)
                }
                HStack {
                    SkeletonBlock(width: 60, height: 14)
                    Spacer(minLength: QuietDesign.Space.small)
                    SkeletonBlock(width: 110, height: 14)
                }
            }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(QuietDesign.Space.group)
    }
}
