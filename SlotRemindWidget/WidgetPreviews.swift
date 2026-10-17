#if DEBUG
    import SwiftUI
    import WidgetKit

    // The states of the small widget (design.md §6), at the widget's real size. Light and dark come from the
    // canvas's appearance toggle; the timeline previews step through an entry per state.

    #Preview("Next evaluation", as: .systemSmall) {
        SlotRemindWidget()
    } timeline: {
        WidgetTimeline.Entry(date: Date(), state: WidgetSamples.evaluation())
        WidgetTimeline.Entry(date: Date(), state: WidgetSamples.evaluationUnderWay())
        WidgetTimeline.Entry(date: Date(), state: WidgetSamples.evaluationAWeekOn())
    }

    #Preview("No evaluation: open slots", as: .systemSmall) {
        SlotRemindWidget()
    } timeline: {
        WidgetTimeline.Entry(date: Date(), state: WidgetSamples.openSlots())
        WidgetTimeline.Entry(date: Date(), state: WidgetSamples.noOpenSlots)
    }

    #Preview("Not signed in", as: .systemSmall) {
        SlotRemindWidget()
    } timeline: {
        WidgetTimeline.Entry(date: Date(), state: WidgetSamples.signedOut)
    }
#endif
