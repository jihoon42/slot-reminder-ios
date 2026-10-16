import SwiftUI

/// The month's logtime day by day (docs/app-ios.md §4 "Home"), latest first: the counted time of each day the
/// server lists, and the logged time under it when the cap cut some of it. Days without a total are not listed.
struct LogtimeDaysView: View {
    let month: LogtimeMonth

    @Environment(\.locale) private var locale

    var body: some View {
        List {
            Section {
                ForEach(month.days.reversed(), id: \.date) { day in
                    LabeledContent {
                        Text(verbatim: HomeText.time(day.countedSeconds, locale: locale))
                    } label: {
                        Text(verbatim: HomeText.dayTitle(day.date, timeZone: month.timeZone, locale: locale))
                        if day.countedSeconds < day.seconds {
                            Text(verbatim: HomeText.logged(day.seconds, locale: locale))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("home.logtime.day.\(day.date.apiString)")
                }
            } header: {
                Text(verbatim: HomeText.monthTitle(month.month, timeZone: month.timeZone, locale: locale))
            } footer: {
                if let cap = month.dailyCapHours {
                    Text(verbatim: HomeText.capNote(capHours: cap, locale: locale))
                }
            }
        }
        .overlay {
            if month.days.isEmpty {
                Text("No logtime this month yet.", comment: "Daily totals: the empty state")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
            }
        }
        .navigationTitle(
            Text("Daily totals", comment: "Home row and screen title: the logtime of each day of the month")
        )
        .navigationBarTitleDisplayMode(.inline)
    }
}
