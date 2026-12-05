import SwiftUI

/// The fifth tab: a month of closed trading days, each filled by what the
/// market did to the book that day, with the contributors of the tapped day
/// underneath. Every decision (which figure, how the weeks lay out, which rows
/// show) lives in `PerformanceCalendarModel`; this file only draws it.
struct PerformanceView: View {
    @Bindable var store: PerformanceStore

    var body: some View {
        ZStack {
            Color(Tokens.surface0).ignoresSafeArea()
            content
        }
        .task { await store.load() }
    }

    @ViewBuilder
    private var content: some View {
        if store.hasNoTrades {
            EmptyState(
                title: "No days to show yet",
                explanation: "Once you record a trade, each closed trading day appears here with what it gained or lost."
            )
        } else {
            switch store.phase {
            case .loading:
                loading
            case .error:
                // The header and toggle stay, so a month that will not load
                // never traps the user away from the ones that did.
                VStack(alignment: .leading, spacing: QuietDesign.Space.group) {
                    header
                    modePicker
                    LoadFailureView(
                        message: PerformanceStore.genericError,
                        isOffline: !store.stale.isConnected
                    ) {
                        Task { await store.load() }
                    }
                }
                .padding(.horizontal, QuietDesign.Space.page)
                .padding(.top, QuietDesign.Space.group)
                .frame(maxHeight: .infinity, alignment: .top)
            case .ready:
                loaded
            }
        }
    }

    private var loading: some View {
        VStack(spacing: QuietDesign.Space.medium) {
            SkeletonBlock(height: 36, cornerRadius: QuietDesign.Radius.control)
            SkeletonBlock(height: 28, cornerRadius: QuietDesign.Radius.control)
            SkeletonBlock(height: 280, cornerRadius: QuietDesign.Radius.group)
        }
        .padding(.horizontal, QuietDesign.Space.page)
        .padding(.top, QuietDesign.Space.group)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var loaded: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: QuietDesign.Space.group) {
                StaleBar(freshness: store.freshness)
                header
                // Another month or mode is another figure, not this one
                // moving: key it so it swaps plainly instead of rolling its
                // digits like a live tick. A refresh of the same month rolls.
                total
                    .id("\(store.visibleMonth)·\(store.mode.rawValue)")
                modePicker
                PerformanceGrid(weeks: store.weeks, selectedDay: store.selectedDay) { day in
                    store.select(day: day)
                }
                if let detail = store.selectedDetail {
                    // Same rule for the selected day: another day or mode is
                    // a new identity and swaps plainly.
                    PerformanceDaySection(detail: detail)
                        .id("\(store.selectedDay ?? "")·\(store.mode.rawValue)")
                }
            }
            .padding(.horizontal, QuietDesign.Space.page)
            .padding(.bottom, 24)
        }
        .hapticRefreshable { await store.load() }
    }

    private var modePicker: some View {
        Picker("Show", selection: $store.mode) {
            ForEach(PerformanceMode.allCases, id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
    }

    private var header: some View {
        HStack(spacing: QuietDesign.Space.small) {
            QuietSectionHeading(title: store.current?.label ?? PerformanceCalendarModel.monthLabel(store.visibleMonth))
            Button {
                Task { await store.showPrevious() }
            } label: {
                Image(systemName: "chevron.left").quietHitRegion()
            }
            .disabled(!store.canShowPrevious)
            .accessibilityLabel("Previous month")
            Button {
                Task { await store.showNext() }
            } label: {
                Image(systemName: "chevron.right").quietHitRegion()
            }
            .disabled(!store.canShowNext)
            .accessibilityLabel("Next month")
        }
        .foregroundStyle(Color(Tokens.accent))
    }

    @ViewBuilder
    private var total: some View {
        if let total = store.monthTotal {
            VStack(alignment: .leading, spacing: QuietDesign.Space.xSmall) {
                QuietLabeledFigure(label: "Month total", value: total.text, direction: total.direction)
                if let caption = total.caption {
                    Text(caption)
                        .font(QuietDesign.TypeRole.metadata)
                        .foregroundStyle(Color(Tokens.textMuted))
                }
            }
        } else {
            QuietLabeledFigure(label: "Month total", value: "—")
        }
    }
}

// MARK: - Grid

struct PerformanceGrid: View {
    let weeks: [[PerformanceCell?]]
    let selectedDay: String?
    let onSelect: (String) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(PerformanceCalendarModel.weekdayHeaders, id: \.self) { header in
                    Text(header)
                        .font(QuietDesign.TypeRole.metadata)
                        .foregroundStyle(Color(Tokens.textMuted))
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(weeks.joined().enumerated()), id: \.offset) { _, cell in
                    if let cell {
                        PerformanceGridCell(cell: cell, isSelected: cell.day == selectedDay) {
                            onSelect(cell.day)
                        }
                    } else {
                        Color.clear.frame(height: 56)
                    }
                }
            }
        }
    }
}

/// One day. The sign is in the text and the label, never only in the fill.
struct PerformanceGridCell: View {
    let cell: PerformanceCell
    let isSelected: Bool
    let action: () -> Void

    private var filled: Bool { cell.fill != .none }

    private var background: Color {
        switch cell.fill {
        case .gain: Color(Tokens.gain)
        case .loss: Color(Tokens.loss)
        case .none: Color(Tokens.surface1)
        }
    }

    private var foreground: Color {
        if filled { return Color(Tokens.accentContrast) }
        return Color(cell.isMuted ? Tokens.textMuted : Tokens.textPrimary)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                HStack(alignment: .top) {
                    Text("\(cell.dayNumber)")
                        .font(QuietDesign.TypeRole.metadata)
                    Spacer(minLength: 0)
                    if cell.badge == .partial || cell.badge == .estimatedAndPartial {
                        Text("·").font(QuietDesign.TypeRole.supporting).bold()
                    }
                }
                Text(cell.text)
                    .font(QuietDesign.TypeRole.tileFigure)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
            }
            .foregroundStyle(foreground)
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(background, in: RoundedRectangle(cornerRadius: QuietDesign.Radius.control))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: QuietDesign.Radius.control)
                        .strokeBorder(Color(Tokens.accent), lineWidth: 2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cell.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Day section

struct PerformanceDaySection: View {
    let detail: PerformanceDayDetail

    var body: some View {
        QuietGroup {
            VStack(alignment: .leading, spacing: QuietDesign.Space.medium) {
                Text(detail.title)
                    .font(QuietDesign.TypeRole.section)
                    .foregroundStyle(Color(Tokens.textPrimary))
                    .accessibilityAddTraits(.isHeader)
                if let figure = detail.figureText {
                    QuietFinancialValue(text: figure, prominent: true, direction: detail.direction)
                }
                ForEach(detail.captions, id: \.self) { caption in
                    Text(caption)
                        .font(QuietDesign.TypeRole.metadata)
                        .foregroundStyle(Color(Tokens.textMuted))
                }
                ForEach(detail.rows) { row in
                    PerformanceContributorRowView(row: row)
                }
            }
        }
    }
}

struct PerformanceContributorRowView: View {
    let row: PerformanceContributorRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: QuietDesign.Space.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label)
                    .font(QuietDesign.TypeRole.body)
                    .foregroundStyle(Color(Tokens.textPrimary))
                Text(row.detail)
                    .font(QuietDesign.TypeRole.metadata)
                    .foregroundStyle(Color(Tokens.textMuted))
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                if let amount = row.amountText {
                    QuietFinancialValue(text: amount, direction: row.direction)
                } else {
                    Text("—").foregroundStyle(Color(Tokens.textMuted))
                }
                if let usd = row.usdText {
                    Text(usd)
                        .font(QuietDesign.TypeRole.metadata)
                        .monospacedDigit()
                        .foregroundStyle(Color(Tokens.textMuted))
                }
                if let note = row.note {
                    Text(note)
                        .font(QuietDesign.TypeRole.metadata)
                        .foregroundStyle(Color(Tokens.textMuted))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension PerformanceCell {
    /// A fixed example for the design catalog and previews.
    static func sample(day: String, number: Int, text: String, fill: PerformanceFill) -> PerformanceCell {
        PerformanceCell(
            day: day,
            dayNumber: number,
            text: text,
            direction: fill == .gain ? .gain : (fill == .loss ? .loss : .neutral),
            fill: fill,
            isMuted: false,
            badge: text.hasPrefix("≈") ? .estimated : .none,
            accessibilityLabel: "\(number), \(text)"
        )
    }
}
