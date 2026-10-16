#if DEBUG
    import APIClient
    import Foundation

    /// The exams behind `-uiTesting`, the previews and the tests (docs/app-ios.md §9): one a week, on Friday from
    /// the sample pattern's origin hour for three hours — over the Friday class of the sample timetable, so the
    /// server would list a conflict, and over the pattern's Friday slot window, so a slot is left open during the
    /// exam. The conflicts and windows are computed from what the fake server holds at the time, as the server
    /// computes them from the agenda's sources.
    enum SampleExams {
        static let name = "Exam Rank 02"
        static let location = "Cluster 3"
        static let campusID = 78
        /// Minutes after the origin hour the exam runs, on Friday.
        static let minutes = 0..<180

        /// The id of the week's exam: a number space of its own, hung on the week like the evaluations' ids.
        static func examID(weekStart: Date) -> Int64 {
            SampleAgenda.weekNumber(of: weekStart) * 10 + 5
        }

        /// When the week's exam is.
        static func bounds(weekStart: Date, originHour: Int, timeZone: TimeZone) -> Range<Date> {
            let friday = TimeRules.day(weekStart, offsetBy: 4, in: timeZone)
            let calendar = TimeRules.calendar(in: timeZone)
            func at(_ minute: Int) -> Date {
                let total = originHour * 60 + minute
                return calendar.date(bySettingHour: total / 60, minute: total % 60, second: 0, of: friday) ?? friday
            }
            return at(minutes.lowerBound)..<at(minutes.upperBound)
        }

        /// `listExams` for `[from, to)`: the exam of every week the range touches that overlaps it, with the
        /// classes and events among `items` it overlaps and the open slot windows among them during it.
        static func list(
            from: Date, to: Date, asOf: Date?, originHour: Int, timeZone: TimeZone,
            items: [Components.Schemas.AgendaItem]
        ) -> Components.Schemas.ExamList {
            var exams: [Components.Schemas.Exam] = []
            var weekStart = TimeRules.weekStart(containing: from, in: timeZone)
            while weekStart < to {
                let bounds = bounds(weekStart: weekStart, originHour: originHour, timeZone: timeZone)
                if bounds.lowerBound < to, bounds.upperBound > from {
                    exams.append(exam(weekStart: weekStart, originHour: originHour, timeZone: timeZone, items: items))
                }
                weekStart = TimeRules.weekStart(weekStart, offsetBy: 1, in: timeZone)
            }
            return Components.Schemas.ExamList(enabled: true, as_of: asOf, items: exams)
        }

        /// The week's exam with what it overlaps among `items`.
        static func exam(
            weekStart: Date, originHour: Int, timeZone: TimeZone, items: [Components.Schemas.AgendaItem]
        ) -> Components.Schemas.Exam {
            let bounds = bounds(weekStart: weekStart, originHour: originHour, timeZone: timeZone)
            let windows = items.compactMap { item -> Components.Schemas.ExamSlotWindow? in
                guard
                    case .slot_window(let window) = item, window.begin_at < bounds.upperBound,
                    window.end_at > bounds.lowerBound
                else {
                    return nil
                }
                return .init(begin_at: window.begin_at, end_at: window.end_at, chunk_count: window.chunk_count)
            }
            return Components.Schemas.Exam(
                id: examID(weekStart: weekStart), name: name, begin_at: bounds.lowerBound, end_at: bounds.upperBound,
                location: location, campus_id: campusID,
                conflicts: SampleAgenda.conflicts(from: bounds.lowerBound, to: bounds.upperBound, among: items),
                open_slot_windows: windows.sorted { $0.begin_at < $1.begin_at })
        }
    }
#endif
