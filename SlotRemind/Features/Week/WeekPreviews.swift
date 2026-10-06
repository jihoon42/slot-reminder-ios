#if DEBUG
    import SwiftUI

    /// The Week tab in the states of docs/design.md §6, drawn from the sample week: the design canvas (§8.3).
    /// Every state has a light and a dark preview. "Now" is fixed — Wednesday 2026-10-07, 10:20 — so the canvas
    /// does not change with the time of day.
    private struct WeekStatePreview: View {
        var variant = SampleAgenda.Variant.full
        var isLoaded = true

        @Environment(\.locale) private var locale

        var body: some View {
            let zone = TimeZone.current
            let now = SampleAgenda.previewNow(in: zone)
            let weekStart = TimeRules.weekStart(containing: now, in: zone)
            let items = SampleAgenda.items(variant, weekStart: weekStart, timeZone: zone)
            let layout = WeekLayout(items: items, weekStart: weekStart, timeZone: zone)
            NavigationStack {
                WeekContent(
                    layout: layout,
                    now: now,
                    isLoaded: isLoaded,
                    placeholder: WeekPlaceholder.make(isLoaded: isLoaded, isLoading: !isLoaded, layout: layout)
                )
                .navigationTitle(
                    Text(verbatim: WeekText.title(weekStart: weekStart, timeZone: zone, now: now, locale: locale))
                )
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    #Preview("Week · everything") {
        WeekStatePreview()
    }

    #Preview("Week · everything · dark") {
        WeekStatePreview().preferredColorScheme(.dark)
    }

    #Preview("Week · nothing this week") {
        WeekStatePreview(variant: .empty)
    }

    #Preview("Week · nothing this week · dark") {
        WeekStatePreview(variant: .empty).preferredColorScheme(.dark)
    }

    #Preview("Week · slot windows only") {
        WeekStatePreview(variant: .slotWindowsOnly)
    }

    #Preview("Week · slot windows only · dark") {
        WeekStatePreview(variant: .slotWindowsOnly).preferredColorScheme(.dark)
    }

    #Preview("Week · evaluations") {
        WeekStatePreview(variant: .evaluations)
    }

    #Preview("Week · evaluations · dark") {
        WeekStatePreview(variant: .evaluations).preferredColorScheme(.dark)
    }

    #Preview("Week · conflicts") {
        WeekStatePreview(variant: .conflicts)
    }

    #Preview("Week · conflicts · dark") {
        WeekStatePreview(variant: .conflicts).preferredColorScheme(.dark)
    }

    #Preview("Week · first load") {
        WeekStatePreview(variant: .empty, isLoaded: false)
    }

    #Preview("Week · first load · dark") {
        WeekStatePreview(variant: .empty, isLoaded: false).preferredColorScheme(.dark)
    }

    #Preview("Week · all-day strip") {
        WeekStatePreview(variant: .allDay)
    }

    #Preview("Week · all-day strip · dark") {
        WeekStatePreview(variant: .allDay).preferredColorScheme(.dark)
    }

    #Preview("Week · longer axis") {
        WeekStatePreview(variant: .extendedAxis)
    }

    #Preview("Week · longer axis · dark") {
        WeekStatePreview(variant: .extendedAxis).preferredColorScheme(.dark)
    }

    #Preview("Week · past midnight") {
        WeekStatePreview(variant: .pastMidnight)
    }

    #Preview("Week · past midnight · dark") {
        WeekStatePreview(variant: .pastMidnight).preferredColorScheme(.dark)
    }
#endif
