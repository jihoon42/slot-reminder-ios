import SwiftUI
import WidgetKit

/// The widget extension's entry point: the one small widget (docs/app-ios.md §4 "위젯").
@main
struct SlotRemindWidgetBundle: WidgetBundle {
    var body: some Widget {
        SlotRemindWidget()
    }
}
