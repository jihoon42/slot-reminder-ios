import SwiftUI

/// The weekly grid (docs/design.md §4.3, §5; app-ios.md §7): seven columns from Monday, a header with the weekday
/// and date, the all-day strip when the week has all-day events, and a scrolling time axis at one point a minute
/// with the blocks of `WeekLayout` on it. The view only draws: where things go is `WeekGridMetrics`, what they say
/// is `WeekText`, and both are tested without it.
///
/// Text here stays at the default size whatever Dynamic Type says (app-ios.md §8): a block is as tall as its
/// minutes, and two caption2 lines are what 30 of them hold.
struct WeekGrid: View {
    let layout: WeekLayout
    /// The current time, from the caller's `TimelineView`: today's circle, the current-time line, the first scroll.
    let now: Date
    /// Whether the week of `layout` has been read, from the cache or the server: the first scroll position is
    /// applied again when it has (`WeekFirstScroll`).
    var isLoaded = true
    /// Changes when the grid should scroll to its first position again (the Today button).
    var scrollTrigger = 0
    /// The edge the next week's content comes in from when `layout.weekStart` changes inside an animation.
    var entersFrom: Edge = .trailing
    var onSelect: (AgendaItem) -> Void = { _ in }
    /// Pull to refresh, when the caller has something to reload.
    var onRefresh: (@Sendable () async -> Void)?
    /// The spot a long press is on: its placeholder is drawn there (design.md §5.10).
    var pressedSlot: GridSlot?
    /// What the dialog on the placeholder offers; nil while the dialog is not up.
    var pressMenu: LongPressMenu?
    /// A long press on an empty spot of the columns (docs/app-ios.md §4).
    var onLongPress: (GridSlot) -> Void = { _ in }
    /// What was picked in the dialog, or that it was closed.
    var onMenuChoice: (LongPressChoice) -> Void = { _ in }

    @Environment(\.locale) private var locale
    @Environment(\.displayScale) private var displayScale
    /// The first scroll position is for the first time the grid shows and for the first week that loads into it,
    /// not for every return to its tab.
    @State private var firstScroll = WeekFirstScroll()
    /// The long press under way has been reported: the gesture keeps changing while the finger is down.
    @State private var pressFired = false

    private static let firstScrollTarget = "week.firstScroll"

    var body: some View {
        GeometryReader { proxy in
            let metrics = WeekGridMetrics(width: proxy.size.width, layout: layout)
            let today = WeekGridMetrics.todayIndex(in: layout, now: now)
            VStack(spacing: 0) {
                header(metrics: metrics, today: today)
                if layout.hasAllDayItems {
                    allDayStrip(metrics: metrics)
                }
                Divider()
                timeline(metrics: metrics, today: today)
            }
        }
        .dynamicTypeSize(.large)
        // The one haptic of the grid: a long press has landed.
        .sensoryFeedback(.impact, trigger: pressedSlot) { _, new in new != nil }
    }

    /// The week slides in from the side it was reached from; the time axis and the lines stay where they are.
    private var weekTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: entersFrom),
            removal: .move(edge: entersFrom == .trailing ? .leading : .trailing)
        )
    }

    /// The part of a row that belongs to one week, in a container that stays put: a transition is carried out by
    /// the nearest container, so without one of its own the clipping below would slide away with the week and the
    /// week would cross the time axis.
    private func sliding(_ content: some View, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            content
                .id(layout.weekStart)
                .transition(weekTransition)
        }
        .frame(width: width, alignment: .topLeading)
        .clipped()
        .padding(.leading, WeekGridMetrics.gutterWidth)
    }

    // MARK: - Header and all-day strip

    private func header(metrics: WeekGridMetrics, today: Int?) -> some View {
        sliding(
            HStack(spacing: 0) {
                ForEach(layout.days) { day in
                    WeekDayHeaderCell(day: day.start, isToday: day.index == today, timeZone: layout.timeZone)
                        .frame(width: metrics.columnWidth)
                }
            },
            width: metrics.columnsWidth
        )
        .padding(.vertical, 4)
    }

    /// One row of 20 pt per all-day event of the busiest day, two at most (design.md §5.5).
    private func allDayStrip(metrics: WeekGridMetrics) -> some View {
        let height = CGFloat(WeekGridMetrics.allDayRowCount(in: layout)) * WeekGridMetrics.allDayRowHeight
        return sliding(
            HStack(alignment: .top, spacing: 0) {
                ForEach(layout.days) { day in
                    VStack(spacing: 0) {
                        let cells = WeekGridMetrics.allDayCells(for: day.allDay)
                        ForEach(cells) { cell in
                            AllDayChip(
                                cell: cell, isFirstRow: cell == cells.first, timeZone: layout.timeZone,
                                onSelect: onSelect)
                        }
                    }
                    .frame(width: metrics.columnWidth, height: height, alignment: .top)
                }
            },
            width: metrics.columnsWidth
        )
        .padding(.bottom, 4)
    }

    // MARK: - Time axis

    private func timeline(metrics: WeekGridMetrics, today: Int?) -> some View {
        let nowMinute = WeekGridMetrics.nowMinute(in: layout, now: now)
        let firstMinute = metrics.firstScrollMinute(nowMinute: nowMinute)
        return ScrollViewReader { reader in
            ScrollView(.vertical) {
                ZStack(alignment: .topLeading) {
                    WeekGridLines(metrics: metrics, locale: locale, hairline: 1 / max(displayScale, 1))
                    scrollTarget(at: metrics.scrollOffset(forMinute: firstMinute))
                    pressLayer(metrics: metrics)
                    blocks(metrics: metrics)
                    if let today, let nowMinute, metrics.showsNowLine(atMinute: nowMinute) {
                        nowLine(metrics: metrics, dayIndex: today, minute: nowMinute)
                    }
                }
                .frame(width: metrics.width, height: metrics.contentHeight, alignment: .topLeading)
            }
            .refreshable {
                await onRefresh?()
            }
            .onAppear {
                if firstScroll.appeared(isLoaded: isLoaded) {
                    reader.scrollTo(Self.firstScrollTarget, anchor: .top)
                }
            }
            // The week arrived after the grid: its all-day strip has just taken its height from this area.
            .onChange(of: isLoaded) {
                if firstScroll.loadedChanged(to: isLoaded) {
                    reader.scrollTo(Self.firstScrollTarget, anchor: .top)
                }
            }
            .onChange(of: scrollTrigger) {
                withAnimation {
                    reader.scrollTo(Self.firstScrollTarget, anchor: .top)
                }
            }
            // A longer axis moves every minute down the content: start over rather than show another time.
            .onChange(of: layout.axisStart) {
                reader.scrollTo(Self.firstScrollTarget, anchor: .top)
            }
        }
    }

    /// An invisible line at the first scroll position (design.md §5.6) for `ScrollViewReader` to aim at.
    private func scrollTarget(at offset: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: offset)
            Color.clear.frame(height: 1).id(Self.firstScrollTarget)
            Spacer(minLength: 0)
        }
        .frame(width: 1)
        .accessibilityHidden(true)
    }

    private func blocks(metrics: WeekGridMetrics) -> some View {
        sliding(
            ZStack(alignment: .topLeading) {
                ForEach(layout.days) { day in
                    DayColumn(day: day, metrics: metrics, timeZone: layout.timeZone, onSelect: onSelect)
                }
                if let pressedSlot {
                    placeholder(for: pressedSlot, metrics: metrics)
                }
            }
            .frame(width: metrics.columnsWidth, height: metrics.contentHeight, alignment: .topLeading),
            width: metrics.columnsWidth
        )
    }

    // MARK: - A long press

    /// Under the blocks and over the lines: an empty spot of the columns takes a long press (docs/app-ios.md
    /// §4). The press and a zero-distance drag run as one gesture, beside the scroll rather than instead of it:
    /// the drag knows where the finger came down, the press says when it has been there for half a second, and
    /// it fails as soon as the finger moves, so scrolling is left alone. A block over this layer takes its own
    /// touches.
    private func pressLayer(metrics: WeekGridMetrics) -> some View {
        Color.clear
            .frame(width: metrics.columnsWidth, height: metrics.contentHeight)
            .contentShape(Rectangle())
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.5)
                    .simultaneously(with: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                    .onChanged { value in
                        guard value.first == true, !pressFired, let touch = value.second?.startLocation else {
                            return
                        }
                        pressFired = true
                        if let slot = metrics.slot(at: touch) {
                            onLongPress(slot)
                        }
                    }
                    .onEnded { _ in
                        pressFired = false
                    }
            )
            .offset(x: WeekGridMetrics.gutterWidth)
            .accessibilityHidden(true)
    }

    /// The hour-long placeholder on the pressed spot (design.md §5.10), with the dialog that asks what to add
    /// there attached to it.
    private func placeholder(for slot: GridSlot, metrics: WeekGridMetrics) -> some View {
        let frame = metrics.placeholderFrame(for: slot)
        let when = WeekText.slotDescription(slot.start(in: layout), timeZone: layout.timeZone, locale: locale)
        // Placed by position, not offset: the dialog is anchored to where the placeholder is laid out, and an
        // offset moves only what is drawn.
        return LongPressPlaceholder(size: frame.size)
            .accessibilityLabel(Text(verbatim: when))
            .accessibilityIdentifier("week.placeholder")
            .confirmationDialog(
                Text(verbatim: when), isPresented: menuIsPresented, titleVisibility: .visible, presenting: pressMenu
            ) { menu in
                Button {
                    onMenuChoice(.addEvent)
                } label: {
                    Text("Add event", comment: "Long-press dialog on the grid: opens the event editor")
                }
                if menu.timetables.isEmpty {
                    Button {
                        onMenuChoice(.createTimetable)
                    } label: {
                        Text("Create timetable", comment: "Timetable list, empty: the button that makes the first one")
                    }
                } else {
                    ForEach(menu.timetables) { timetable in
                        Button {
                            onMenuChoice(.addClass(timetable))
                        } label: {
                            Text(
                                "Add class to \(timetable.name)",
                                comment: "Long-press dialog on the grid: opens the class editor for this timetable")
                        }
                    }
                }
            }
            .position(x: frame.midX, y: frame.midY)
            .zIndex(2000)
    }

    private var menuIsPresented: Binding<Bool> {
        Binding {
            pressMenu != nil
        } set: { isPresented in
            if !isPresented {
                onMenuChoice(.dismissed)
            }
        }
    }

    /// Today's column only: a 1 pt line in the conflict colour with a 6 pt dot on the column's leading edge
    /// (design.md §5.4).
    private func nowLine(metrics: WeekGridMetrics, dayIndex: Int, minute: Int) -> some View {
        let x = WeekGridMetrics.gutterWidth + metrics.columnX(dayIndex)
        let y = metrics.y(forMinute: minute)
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Token.conflictBadge)
                .frame(width: metrics.columnWidth, height: WeekGridMetrics.nowLineWidth)
                .offset(x: x, y: y - WeekGridMetrics.nowLineWidth / 2)
            Circle()
                .fill(Token.conflictBadge)
                .frame(width: WeekGridMetrics.nowDotSize, height: WeekGridMetrics.nowDotSize)
                .offset(x: x - WeekGridMetrics.nowDotSize / 2, y: y - WeekGridMetrics.nowDotSize / 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The weekday over a column and the day of the month under it; today's number sits in an 18 pt accent circle
/// (design.md §5.4).
private struct WeekDayHeaderCell: View {
    let day: Date
    let isToday: Bool
    let timeZone: TimeZone

    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: WeekText.weekdayLabel(day, timeZone: timeZone, locale: locale))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(WeekText.dayNumber(day, timeZone: timeZone), format: .number)
                .font(.footnote)
                .foregroundStyle(isToday ? Token.onAccent : Color.primary)
                .frame(minWidth: WeekGridMetrics.todayCircleSize, minHeight: WeekGridMetrics.todayCircleSize)
                .background {
                    if isToday {
                        Circle()
                            .fill(Token.accent)
                            .frame(width: WeekGridMetrics.todayCircleSize, height: WeekGridMetrics.todayCircleSize)
                    }
                }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: WeekText.dayDescription(day, timeZone: timeZone, locale: locale)))
        .accessibilityAddTraits(isToday ? [.isHeader, .isSelected] : .isHeader)
    }
}

/// One cell of the all-day strip: an event as a chip in its colour, or `+n` for the ones without a row
/// (design.md §5.5).
private struct AllDayChip: View {
    let cell: WeekGridMetrics.AllDayCell
    /// The first row's touch target reaches up over the header, which takes no touches, to be 44 pt tall.
    let isFirstRow: Bool
    let timeZone: TimeZone
    let onSelect: (AgendaItem) -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        switch cell {
        case .item(let item):
            Button {
                onSelect(item)
            } label: {
                chip(Text(verbatim: item.displayTitle), fill: fill(for: item))
                    .contentShape(RaisedRectangle(by: isFirstRow ? Self.reach : 0))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                Text(verbatim: WeekText.accessibilityLabel(for: item, timeZone: timeZone, locale: locale))
            )
            .accessibilityIdentifier("week.allDay.\(item.id)")
        case .more(let count):
            chip(
                Text("+\(count)", comment: "Week grid, all-day strip: how many more all-day events the day has"),
                fill: Token.blockClassDefault
            )
            .accessibilityLabel(
                Text(
                    "\(count) more all-day events",
                    comment: "VoiceOver, all-day strip: the +n chip for events that have no row of their own")
            )
        }
    }

    private static let reach = WeekGridMetrics.minimumTapHeight - WeekGridMetrics.allDayRowHeight

    /// A chip is a fill, like a class: the event's colour, or the default.
    private func fill(for item: AgendaItem) -> Color {
        Token.classColor(hex: item.color) ?? Token.blockClassDefault
    }

    private func chip(_ text: Text, fill: Color) -> some View {
        text
            .font(.caption2)
            .lineLimit(1)
            .foregroundStyle(.primary)
            .padding(.horizontal, WeekGridMetrics.blockPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: WeekGridMetrics.allDayRowHeight - 2)
            .background(fill, in: RoundedRectangle(cornerRadius: WeekGridMetrics.blockCornerRadius))
            .padding(.trailing, WeekGridMetrics.columnGap)
            .frame(height: WeekGridMetrics.allDayRowHeight)
    }
}

/// A view's rectangle with its top edge moved up, for a touch target taller than what is drawn.
private struct RaisedRectangle: Shape {
    let by: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY - by, width: rect.width, height: rect.height + by))
    }
}

/// What does not move with the week: an hour line across the columns for every full hour with its label on the
/// time axis, short marks for the quarters at the edge of the axis, and the lines between the columns.
private struct WeekGridLines: View {
    let metrics: WeekGridMetrics
    let locale: Locale
    /// One device pixel.
    let hairline: CGFloat

    var body: some View {
        Canvas { context, size in
            let gutter = WeekGridMetrics.gutterWidth
            let line = GraphicsContext.Shading.color(Color(uiColor: .separator))
            var hours = Path()
            var quarters = Path()
            for minute in stride(from: metrics.axisStart, through: metrics.axisEnd, by: 15) {
                let y = metrics.y(forMinute: minute) + hairline / 2
                if minute.isMultiple(of: 60) {
                    hours.move(to: CGPoint(x: gutter, y: y))
                    hours.addLine(to: CGPoint(x: size.width, y: y))
                    context.draw(
                        Text(verbatim: WeekText.hourLabel(minute / 60, locale: locale))
                            .font(.caption2)
                            .foregroundStyle(.secondary),
                        at: CGPoint(x: gutter - 2 * WeekGridMetrics.blockPadding, y: y),
                        anchor: .trailing
                    )
                } else {
                    quarters.move(to: CGPoint(x: gutter - WeekGridMetrics.tickLength, y: y))
                    quarters.addLine(to: CGPoint(x: gutter, y: y))
                }
            }
            var columns = Path()
            for day in 0..<7 {
                let x = gutter + metrics.columnX(day) - hairline / 2
                columns.move(to: CGPoint(x: x, y: 0))
                columns.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.stroke(columns, with: line, lineWidth: hairline)
            context.stroke(hours, with: line, lineWidth: hairline)
            context.stroke(quarters, with: line, lineWidth: hairline)
        }
        .accessibilityHidden(true)
    }
}
