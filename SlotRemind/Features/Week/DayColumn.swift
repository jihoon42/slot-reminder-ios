import SwiftUI

/// The blocks of one day (docs/design.md §5), placed by `WeekGridMetrics` in the grid's columns area. Each block is
/// a button whose frame is the touch target — at least 44 pt tall (§4.3) — with the drawn block centred in it.
struct DayColumn: View {
    let day: WeekLayout.Day
    let metrics: WeekGridMetrics
    let timeZone: TimeZone
    let onSelect: (AgendaItem) -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        ForEach(day.blocks) { block in
            let frame = metrics.frame(for: block)
            let target = WeekGridMetrics.tapFrame(for: frame)
            Button {
                onSelect(block.item)
            } label: {
                WeekBlockView(
                    block: block, size: frame.size, badgeOverhang: metrics.conflictBadgeOverhang(for: frame)
                )
                .frame(width: target.width, height: target.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                Text(verbatim: WeekText.accessibilityLabel(for: block.item, timeZone: timeZone, locale: locale))
            )
            .accessibilityIdentifier("week.block.\(block.id)")
            .offset(x: target.minX, y: target.minY)
            .zIndex(WeekGridMetrics.zIndex(for: block))
        }
    }
}

/// One block as design.md §5 draws its kind: a class is a fill in its colour, an evaluation an accent fill, a slot
/// window a dashed outline over an 8% tint (open, not booked), a personal event an outline. Text is caption2, one
/// or two lines by the block's height (§4.2). A block cut at midnight has square corners on the cut side.
struct WeekBlockView: View {
    let block: WeekLayout.Block
    let size: CGSize
    /// How far the conflict badge may stick out past the trailing edge.
    let badgeOverhang: CGFloat

    private var shape: UnevenRoundedRectangle {
        let top = block.isContinuation ? 0 : WeekGridMetrics.blockCornerRadius
        let bottom = block.continues ? 0 : WeekGridMetrics.blockCornerRadius
        return UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            text
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(shape)
        .overlay(alignment: .topTrailing) {
            if block.hasConflict {
                ConflictBadge()
                    .offset(x: badgeOverhang, y: -WeekGridMetrics.conflictBadgeOverhang)
            }
        }
    }

    @ViewBuilder private var background: some View {
        switch block.item {
        case .classOccurrence(let occurrence):
            shape.fill(Token.classColor(hex: occurrence.color) ?? Token.blockClassDefault)
        case .evaluation:
            shape.fill(Token.blockEvaluation)
        case .slotWindow:
            // Opaque under the tint: the text of a class below must not show through next to this block's own.
            shape.fill(Color(uiColor: .systemBackground))
            shape.fill(Token.blockSlotWindow.opacity(WeekGridMetrics.slotWindowFillOpacity))
            shape.strokeBorder(
                Token.blockSlotWindow,
                style: StrokeStyle(lineWidth: WeekGridMetrics.slotWindowBorderWidth, dash: [4, 2])
            )
        case .event(let event):
            shape.fill(Color(uiColor: .systemBackground))
            shape.strokeBorder(
                Token.eventBorderColor(hex: event.color) ?? Token.blockEvent,
                lineWidth: WeekGridMetrics.eventBorderWidth
            )
        }
    }

    private var foreground: Color {
        switch block.kind {
        case .classOccurrence, .event: .primary
        case .evaluation: Token.onAccent
        case .slotWindow: Token.blockSlotWindow
        }
    }

    @ViewBuilder private var text: some View {
        let lines = WeekGridMetrics.textLineCount(forHeight: size.height)
        if lines > 0 {
            let label = WeekText.blockLabel(for: block.item)
            let clips = WeekGridMetrics.clipsText(forWidth: size.width)
            VStack(alignment: .leading, spacing: 0) {
                // Without a second line of its own the title may use both (fr "Créneau ouvert").
                let titleLines = label.subtitle == nil ? lines : 1
                line(label.title, font: .caption2.weight(.semibold), limit: titleLines, clips: clips)
                if lines == 2, let subtitle = label.subtitle {
                    line(subtitle, font: .caption2, limit: 1, clips: clips)
                }
            }
            .foregroundStyle(foreground)
            .multilineTextAlignment(.leading)
            .allowsTightening(true)
            .frame(width: max(size.width - 2 * WeekGridMetrics.blockPadding, 0), alignment: .leading)
            .clipped()
            .padding(.leading, WeekGridMetrics.blockPadding)
            .padding(.top, WeekGridMetrics.textTopPadding(forHeight: size.height, lines: lines))
        }
    }

    /// One line of the block's text: cut with an ellipsis, or — in a lane too narrow for a letter and an ellipsis —
    /// simply cut off where the block ends.
    private func line(_ string: String, font: Font, limit: Int, clips: Bool) -> some View {
        Text(verbatim: string)
            .font(font)
            .lineLimit(clips ? 1 : limit)
            .fixedSize(horizontal: clips, vertical: false)
    }
}

/// What a long press leaves on an empty spot until the dialog is answered (design.md §5.10): an hour in the
/// column, a 2 pt accent outline over a 20% accent fill with a plus in the middle — solid where a slot window is
/// dashed, so the two are not taken for each other.
struct LongPressPlaceholder: View {
    let size: CGSize

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: WeekGridMetrics.blockCornerRadius)
    }

    var body: some View {
        shape
            .fill(Token.accent.opacity(WeekGridMetrics.placeholderFillOpacity))
            .overlay {
                shape.strokeBorder(Token.accent, lineWidth: WeekGridMetrics.placeholderBorderWidth)
            }
            .overlay {
                Image(systemName: "plus")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Token.accent)
            }
            .frame(width: size.width, height: size.height)
    }
}

/// The mark on a 42 item that the server found overlapping a class or event (design.md §5.3): a 14 pt circle in
/// the conflict colour with a white exclamation mark. VoiceOver hears the conflict in the block's label instead.
struct ConflictBadge: View {
    var body: some View {
        Image(systemName: "exclamationmark")
            .font(.caption2.weight(.bold))
            .imageScale(.small)
            .foregroundStyle(.white)
            .frame(width: WeekGridMetrics.conflictBadgeSize, height: WeekGridMetrics.conflictBadgeSize)
            .background(Token.conflictBadge, in: Circle())
            .accessibilityHidden(true)
    }
}
