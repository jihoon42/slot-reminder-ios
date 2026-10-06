import SwiftUI
import UIKit

/// A time of day in quarter hours: the system's compact time picker with a 15-minute interval.
///
/// The one UIKit view of the editors (docs/app-ios.md §2). SwiftUI's `DatePicker` cannot be given a minute
/// interval; `UIDatePicker` can, and it is wrapped here as it is — the system's control, nothing drawn. The picker
/// counts in GMT from the reference date, so what it holds is the minutes after midnight and nothing of the
/// device's zone (`QuarterHour`); the clock, 12 or 24 hours, is the environment's locale.
struct QuarterHourPicker: UIViewRepresentable {
    /// Minutes after midnight. A value off the quarter hour — another client stored it — stays as it is until the
    /// user picks a time.
    @Binding var minute: Int
    /// An end time: 00:00 stands for 24:00, the end of the day.
    var isEnd = false
    /// For UI tests.
    var identifier: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .compact
        picker.minuteInterval = QuarterHour.step
        picker.calendar = TimeRules.calendar(in: .gmt)
        picker.timeZone = .gmt
        picker.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        // As wide as its time and no wider: the row's day menu takes what is left.
        picker.setContentHuggingPriority(.required, for: .horizontal)
        picker.setContentCompressionResistancePriority(.required, for: .horizontal)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.parent = self
        if picker.locale != context.environment.locale {
            picker.locale = context.environment.locale
        }
        picker.isEnabled = context.environment.isEnabled
        picker.accessibilityIdentifier = identifier
        let date = QuarterHour.pickerDate(forMinute: minute)
        if picker.date != date {
            picker.date = date
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIDatePicker, context: Context) -> CGSize? {
        uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: QuarterHourPicker

        init(_ parent: QuarterHourPicker) {
            self.parent = parent
        }

        @objc func valueChanged(_ picker: UIDatePicker) {
            parent.minute = QuarterHour.minute(forPickerDate: picker.date, isEnd: parent.isEnd)
        }
    }
}
