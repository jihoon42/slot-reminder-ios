#if DEBUG
    import APIClient
    import SwiftUI

    /// The Home tab in the states of docs/design.md §6, each light and dark: loaded with both sections, loading,
    /// failed, a reload that failed over a loaded list, both mirrors off, the logtime with days over the cap, a
    /// baseline reached, a campus without marks or cap, not read yet; the exams empty, with a conflict and an open
    /// slot, not read yet; the daily totals; the exam sheet. "Now" is the Week previews' fixed moment.
    private enum HomeSample {
        static let now = SampleAgenda.previewNow(in: .current)
        static let weekStart = TimeRules.weekStart(containing: now, in: .current)

        static var logtime: LogtimeMonth {
            LogtimeMonth(
                SampleLogtime.month(requested: nil, now: now, asOf: now.addingTimeInterval(-1500), timeZone: .current))
                ?? LogtimeMonth(
                    month: LocalDate(now, in: .current), timeZoneIdentifier: TimeZone.current.identifier,
                    isEnabled: true, asOf: now, days: [], totalSeconds: 0, countedSeconds: 0, baselineHours: [40, 80],
                    dailyCapHours: 12)
        }

        /// Eighty-two hours counted: the first mark reached, the second close.
        static var reached: LogtimeMonth {
            let base = logtime
            let days = (1...20).map { day in
                LogtimeDay(
                    date: LocalDate(year: base.month.year, month: base.month.month, day: day), seconds: 4 * 3600 + 600,
                    countedSeconds: 4 * 3600 + 600)
            }
            return LogtimeMonth(
                month: base.month, timeZoneIdentifier: base.timeZoneIdentifier, isEnabled: true, asOf: now,
                days: days, totalSeconds: days.map(\.seconds).reduce(0, +),
                countedSeconds: days.map(\.countedSeconds).reduce(0, +), baselineHours: [40, 80], dailyCapHours: 12)
        }

        /// A campus the server has no marks or cap for.
        static var plainCampus: LogtimeMonth {
            let base = logtime
            return LogtimeMonth(
                month: base.month, timeZoneIdentifier: base.timeZoneIdentifier, isEnabled: true, asOf: base.asOf,
                days: base.days, totalSeconds: base.totalSeconds, countedSeconds: base.totalSeconds, baselineHours: [],
                dailyCapHours: nil)
        }

        static var notRead: LogtimeMonth {
            LogtimeMonth(
                month: logtime.month, timeZoneIdentifier: logtime.timeZoneIdentifier, isEnabled: true, asOf: nil,
                days: [], totalSeconds: 0, countedSeconds: 0, baselineHours: [40, 80], dailyCapHours: 12)
        }

        static var disabled: LogtimeMonth {
            LogtimeMonth(
                month: logtime.month, timeZoneIdentifier: logtime.timeZoneIdentifier, isEnabled: false, asOf: nil,
                days: [], totalSeconds: 0, countedSeconds: 0, baselineHours: [], dailyCapHours: nil)
        }

        static var exams: ExamList {
            let items = SampleAgenda.week(start: weekStart, originHour: 9, timeZone: .current, variant: .full)
            let thisWeek = SampleExams.exam(weekStart: weekStart, originHour: 9, timeZone: .current, items: items)
            let nextWeek = SampleExams.exam(
                weekStart: TimeRules.weekStart(weekStart, offsetBy: 1, in: .current), originHour: 9,
                timeZone: .current, items: [])
            return ExamList(
                isEnabled: true, asOf: now.addingTimeInterval(-7200), items: [thisWeek, nextWeek].map(Exam.init))
        }

        static var noExams: ExamList { ExamList(isEnabled: true, asOf: now, items: []) }
        static var examsNotRead: ExamList { ExamList(isEnabled: true, asOf: nil, items: []) }
        static var examsDisabled: ExamList { ExamList(isEnabled: false, asOf: nil, items: []) }
    }

    private struct HomePreview: View {
        var logtime: LogtimeMonth? = HomeSample.logtime
        var exams: ExamList? = HomeSample.exams
        var loadState = HomeStore.LoadState.loaded

        var body: some View {
            NavigationStack {
                HomeContent(logtime: logtime, exams: exams, loadState: loadState, now: HomeSample.now)
                    .navigationTitle(
                        Text(
                            "Home",
                            comment: "Tab title: this month's logtime and the exams the user is registered for"))
            }
        }
    }

    #Preview("Home · loaded") {
        HomePreview()
    }

    #Preview("Home · loaded · dark") {
        HomePreview().preferredColorScheme(.dark)
    }

    #Preview("Home · loading") {
        HomePreview(logtime: nil, exams: nil, loadState: .loading)
    }

    #Preview("Home · could not load") {
        HomePreview(logtime: nil, exams: nil, loadState: .failed(.network))
    }

    #Preview("Home · reload failed") {
        HomePreview(loadState: .failed(.network))
    }

    #Preview("Home · both off") {
        HomePreview(logtime: HomeSample.disabled, exams: HomeSample.examsDisabled)
    }

    #Preview("Home · both off · dark") {
        HomePreview(logtime: HomeSample.disabled, exams: HomeSample.examsDisabled).preferredColorScheme(.dark)
    }

    #Preview("Home · baseline reached") {
        HomePreview(logtime: HomeSample.reached, exams: HomeSample.noExams)
    }

    #Preview("Home · campus without marks") {
        HomePreview(logtime: HomeSample.plainCampus, exams: HomeSample.examsNotRead)
    }

    #Preview("Home · not read yet") {
        HomePreview(logtime: HomeSample.notRead, exams: HomeSample.examsNotRead)
    }

    #Preview("Home · daily totals") {
        NavigationStack {
            LogtimeDaysView(month: HomeSample.logtime)
        }
    }

    #Preview("Home · daily totals · dark") {
        NavigationStack {
            LogtimeDaysView(month: HomeSample.logtime)
        }
        .preferredColorScheme(.dark)
    }

    #Preview("Exam · sheet") {
        Color.clear
            .sheet(isPresented: .constant(true)) {
                ExamDetailSheet(exam: HomeSample.exams.items[0])
            }
    }

    #Preview("Exam · sheet · dark") {
        Color.clear
            .sheet(isPresented: .constant(true)) {
                ExamDetailSheet(exam: HomeSample.exams.items[0])
            }
            .preferredColorScheme(.dark)
    }

    #Preview("Exam · sheet · nothing overlapping") {
        Color.clear
            .sheet(isPresented: .constant(true)) {
                ExamDetailSheet(exam: HomeSample.exams.items[1])
            }
    }
#endif
