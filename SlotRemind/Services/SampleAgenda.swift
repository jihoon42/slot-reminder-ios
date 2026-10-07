#if DEBUG
    import APIClient
    import Foundation

    /// A made-up week, the one fixture behind everything that runs without a server (docs/app-ios.md §9): the
    /// `-uiTesting` server answers with it, previews draw it and tests read it. It is built from the spec's types,
    /// so what it holds is what the server could send; logins are invented.
    ///
    /// Every week has the same pattern, so there is always something upcoming and any week the grid moves to has
    /// content. The pattern hangs on an origin hour rather than fixed times of day: the server picks the hour the
    /// grid first scrolls to (`originHour(now:timeZone:)`), so whenever the app is started the whole pattern is on
    /// the first screen — screenshots and the smoke test do not depend on the time of day.
    ///
    /// The classes are not part of the pattern: they are the occurrences of timetable sets (`SampleTimetables`, or
    /// the sets the `-uiTesting` server holds after the Timetable tab changed them), and the evaluations and slot
    /// windows get the classes they overlap as conflicts from those occurrences, as the server computes them.
    enum SampleAgenda {
        /// The pattern's shapes: the full week and the single states of docs/design.md §6.
        enum Variant: Equatable, Sendable, CaseIterable {
            /// Everything at once: what the `-uiTesting` server sends.
            case full
            /// Nothing: the reassuring week.
            case empty
            /// Open slot windows only.
            case slotWindowsOnly
            /// Classes and evaluations that do not touch.
            case evaluations
            /// An evaluation over a class and a slot window over an event, both marked by the server.
            case conflicts
            /// All-day events: one over two days, and a day with three.
            case allDay
            /// A class from 06:40 and an event until 23:30: the axis grows to 06:00–24:00.
            case extendedAxis
            /// An event from 23:00 to 00:30: cut in two at midnight, and the axis covers the whole day.
            case pastMidnight
        }

        /// The hours the pattern may start at: its last item ends 4 h 15 min later, inside the default axis.
        static let originHours = 8...15

        /// The logins of the two accounts the `-uiTesting` server knows: the reviewer's demo account and a regular
        /// student. Invented, like every login in the pattern.
        static let demoLogin = "demo"
        static let studentLogin = "student1"

        /// The hour to hang the pattern on so that it is on screen at the grid's first scroll position: the
        /// current hour while now is on the default axis, kept within `originHours`; 08:00 otherwise.
        static func originHour(now: Date, timeZone: TimeZone) -> Int {
            let hour = TimeRules.wallClockMinutes(now, in: timeZone) / 60
            let axis = (WeekLayout.defaultAxisStart / 60)..<(WeekLayout.defaultAxisEnd / 60)
            guard axis.contains(hour) else { return originHours.lowerBound }
            return min(max(hour, originHours.lowerBound), originHours.upperBound)
        }

        /// `getAgenda` for `[from, to)`: the pattern of every week the range touches, cut to the range, in the
        /// server's order (start, then class, event, evaluation, slot window).
        ///
        /// - Parameters:
        ///   - login: whose agenda it is: the evaluations name this login as the user.
        ///   - lastSyncAt: when 42 was last read for this user; nil for the demo account, which has no sync.
        ///   - timetables: the sets whose cells become the classes; the sample sets as of `now` when nil.
        static func agenda(
            from: Date, to: Date, now: Date, originHour: Int, timeZone: TimeZone, variant: Variant = .full,
            login: String = demoLogin, lastSyncAt: Date?, timetables: [Components.Schemas.Timetable]? = nil
        ) -> Components.Schemas.Agenda {
            let sets = timetables ?? SampleTimetables.sets(now: now, originHour: originHour, timeZone: timeZone)
            var items: [Components.Schemas.AgendaItem] = []
            var weekStart = TimeRules.weekStart(containing: from, in: timeZone)
            while weekStart < to {
                items += week(
                    start: weekStart, originHour: originHour, timeZone: timeZone, variant: variant, login: login,
                    timetables: sets)
                weekStart = TimeRules.weekStart(weekStart, offsetBy: 1, in: timeZone)
            }
            items = items.filter { item in
                let bounds = AgendaStore.bounds(of: item)
                return bounds.start < to && bounds.end > from
            }
            return Components.Schemas.Agenda(
                from: from, to: to, generated_at: now, last_sync_at: lastSyncAt, items: items)
        }

        /// One week of the pattern as the screens' own type, for previews and tests.
        static func items(
            _ variant: Variant = .full, weekStart: Date, originHour: Int = 9, timeZone: TimeZone,
            login: String = demoLogin
        ) -> [AgendaItem] {
            week(start: weekStart, originHour: originHour, timeZone: timeZone, variant: variant, login: login)
                .map(AgendaItem.init)
        }

        /// The moment previews are drawn at: Wednesday 2026-10-07, 10:20 in `timeZone` — inside the pattern when it
        /// hangs on the default origin of 09:00.
        static func previewNow(in timeZone: TimeZone) -> Date {
            let components = DateComponents(year: 2026, month: 10, day: 7, hour: 10, minute: 20)
            return TimeRules.calendar(in: timeZone).date(from: components) ?? Date(timeIntervalSince1970: 1_791_336_000)
        }

        /// The account the reviewer login of the `-uiTesting` server gives: the demo user, in the device's zone.
        static func user(timeZone: TimeZone) -> Components.Schemas.User {
            Components.Schemas.User(
                id: -1, login: demoLogin, display_name: "Demo Student", campus_id: 78, timezone: timeZone.identifier,
                locale: .en, is_demo: true, created_at: Date(timeIntervalSince1970: 1_788_220_800)
            )
        }

        /// The account a 42 login gives on the `-uiTesting` server: a regular student, whose 42 data is synced and
        /// whose zone on the server may not be the device's.
        static func student(timeZoneIdentifier: String) -> Components.Schemas.User {
            Components.Schemas.User(
                id: 4242, login: studentLogin, display_name: "Sample Student", campus_id: 78,
                timezone: timeZoneIdentifier, locale: .en, is_demo: false,
                created_at: Date(timeIntervalSince1970: 1_788_220_800)
            )
        }

        // MARK: - The pattern

        /// - Parameter timetables: the sets whose cells become the week's classes; the sample sets as of the week
        ///   itself when nil — what previews and tests of one week mean.
        static func week(
            start weekStart: Date, originHour: Int, timeZone: TimeZone, variant: Variant, login: String = demoLogin,
            timetables: [Components.Schemas.Timetable]? = nil
        ) -> [Components.Schemas.AgendaItem] {
            let pattern = Pattern(weekStart: weekStart, originHour: originHour, timeZone: timeZone, login: login)
            let sets = timetables ?? SampleTimetables.sets(now: weekStart, originHour: originHour, timeZone: timeZone)
            let classes = SampleTimetables.occurrences(
                of: sets, from: weekStart, to: TimeRules.weekStart(weekStart, offsetBy: 1, in: timeZone),
                timeZone: timeZone)
            /// The classes on some days of the week, 0 = Monday.
            func lessons(_ days: Set<Int>) -> [Components.Schemas.AgendaItem] {
                classes.filter { days.contains(pattern.dayIndex(of: $0.starts_at)) }.map { ._class($0) }
            }
            let items: [Components.Schemas.AgendaItem]
            switch variant {
            case .full:
                items =
                    lessons(Set(0...6)) + [pattern.mondayEvaluation] + pattern.tuesdayConflict
                    + [pattern.wednesdaySlot] + pattern.thursday + pattern.allDay + pattern.weekend
            case .empty:
                items = []
            case .slotWindowsOnly:
                items = [pattern.slot(day: 2, from: 30, to: 90), pattern.slot(day: 4, from: 60, to: 75)]
            case .evaluations:
                items = lessons([2, 3]) + [pattern.wednesdaySlot] + pattern.thursday
            case .conflicts:
                items = lessons([0]) + [pattern.mondayEvaluation] + pattern.tuesdayConflict
            case .allDay:
                items = pattern.allDay + [pattern.slot(day: 2, from: 30, to: 90)]
            case .extendedAxis:
                items = lessons([2]) + [pattern.wednesdaySlot] + pattern.outsideDefaultAxis
            case .pastMidnight:
                items = lessons([2]) + [pattern.wednesdaySlot, pattern.nightShift(from: 1380, to: 1470)]
            }
            return withClassConflicts(items).sorted { lhs, rhs in
                let left = AgendaStore.bounds(of: lhs).start
                let right = AgendaStore.bounds(of: rhs).start
                return left != right ? left < right : rank(lhs) < rank(rhs)
            }
        }

        /// Every evaluation and slot window with the classes among `items` that it overlaps, ahead of the events
        /// the pattern already names: the server's conflicts are by start, a class before an event
        /// (`schedule.Conflicts`). Half-open, as there: a class that ends when the item begins is no conflict.
        static func withClassConflicts(
            _ items: [Components.Schemas.AgendaItem]
        ) -> [Components.Schemas.AgendaItem] {
            let classes = items.compactMap { item -> Components.Schemas.ClassOccurrence? in
                if case ._class(let occurrence) = item { return occurrence }
                return nil
            }
            func conflicts(
                from begin: Date, to end: Date, events: [Components.Schemas.ConflictRef]
            ) -> [Components.Schemas.ConflictRef] {
                let overlapping = classes.filter { $0.starts_at < end && begin < $0.ends_at }.map {
                    Components.Schemas.ConflictRef(
                        _type: ._class, id: $0.item_id, title: $0.title, starts_at: $0.starts_at, ends_at: $0.ends_at)
                }
                return (overlapping + events.filter { $0._type == .event }).sorted { lhs, rhs in
                    if lhs.starts_at != rhs.starts_at { return lhs.starts_at < rhs.starts_at }
                    if lhs._type != rhs._type { return lhs._type == ._class }
                    return (lhs.id ?? 0) < (rhs.id ?? 0)
                }
            }
            return items.map { item in
                switch item {
                case .evaluation(var evaluation):
                    evaluation.conflicts = conflicts(
                        from: evaluation.begin_at, to: evaluation.end_at, events: evaluation.conflicts)
                    return .evaluation(evaluation)
                case .slot_window(var window):
                    window.conflicts = conflicts(from: window.begin_at, to: window.end_at, events: window.conflicts)
                    return .slot_window(window)
                case ._class, .event:
                    return item
                }
            }
        }

        private static func rank(_ item: Components.Schemas.AgendaItem) -> Int {
            switch item {
            case ._class: 0
            case .event: 1
            case .evaluation: 2
            case .slot_window: 3
            }
        }

        /// The pieces of one week. Days are 0 = Monday … 6 = Sunday; times are minutes after the origin hour.
        private struct Pattern {
            let weekStart: Date
            let originHour: Int
            let timeZone: TimeZone
            /// The user's own login, where the evaluations name them.
            let login: String

            /// Ids change from week to week, as the server's would.
            private var weekNumber: Int64 { Int64((weekStart.timeIntervalSince1970 / 604_800).rounded()) }

            func midnight(_ day: Int) -> Date {
                TimeRules.day(weekStart, offsetBy: day, in: timeZone)
            }

            /// Wall-clock time on a day of the week, as minutes after the origin hour.
            func at(_ day: Int, _ minutes: Int) -> Date {
                clock(day, originHour * 60 + minutes)
            }

            /// Wall-clock time on a day of the week, as minutes after midnight.
            func clock(_ day: Int, _ minutes: Int) -> Date {
                let midnight = midnight(day)
                return TimeRules.calendar(in: timeZone)
                    .date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: midnight) ?? midnight
            }

            /// Which day of the week `date` is on, 0 = Monday.
            func dayIndex(of date: Date) -> Int {
                let calendar = TimeRules.calendar(in: timeZone)
                let day = calendar.startOfDay(for: date)
                return calendar.dateComponents([.day], from: weekStart, to: day).day ?? 0
            }

            func event(
                _ id: Int64, _ title: String, color: String? = nil, place: String? = nil, memo: String? = nil,
                starts: Date, ends: Date, allDay: Bool = false
            ) -> Components.Schemas.PersonalEvent {
                Components.Schemas.PersonalEvent(
                    _type: .event, id: weekNumber * 10 + id, title: title, starts_at: starts, ends_at: ends,
                    all_day: allDay, location: place, memo: memo, color: color)
            }

            func slot(
                day: Int, from: Int, to: Int, conflicts: [Components.Schemas.ConflictRef] = []
            ) -> Components.Schemas.AgendaItem {
                .slot_window(
                    Components.Schemas.SlotWindow(
                        _type: .slot_window, begin_at: at(day, from), end_at: at(day, to),
                        chunk_count: (to - from) / 15, conflicts: conflicts))
            }

            /// Monday: the user evaluates Philosophers — in the middle of Operating systems, while the timetable
            /// has that class there.
            var mondayEvaluation: Components.Schemas.AgendaItem {
                .evaluation(
                    Components.Schemas.Evaluation(
                        _type: .evaluation, id: weekNumber * 10 + 1, role: .corrector, status: .scheduled,
                        begin_at: at(0, 60), end_at: at(0, 90), duration_seconds: 1800,
                        project: .init(value1: .init(id: 1334, name: "Philosophers", slug: "42cursus-philosophers")),
                        team: .init(id: weekNumber * 10 + 1, name: "student2's group"), corrector_login: login,
                        corrected_logins: ["student2"], conflicts: []))
            }

            /// Tuesday: a slot window left open over the second half of a dentist appointment.
            var tuesdayConflict: [Components.Schemas.AgendaItem] {
                let dentist = event(
                    1, "Dentist", color: "#FBD5DC", memo: "Check-up", starts: at(1, 150), ends: at(1, 240))
                let window = slot(
                    day: 1, from: 180, to: 240,
                    conflicts: [
                        .init(
                            _type: .event, id: dentist.id, title: dentist.title, starts_at: dentist.starts_at,
                            ends_at: dentist.ends_at)
                    ])
                return [.event(dentist), window]
            }

            /// Wednesday: an open slot window, before the class without a colour.
            var wednesdaySlot: Components.Schemas.AgendaItem {
                slot(day: 2, from: 30, to: 90)
            }

            /// Thursday: an event beside the morning's class (two lanes), then the user's own project is evaluated
            /// by someone 42 does not name yet.
            var thursday: [Components.Schemas.AgendaItem] {
                let evaluation = Components.Schemas.Evaluation(
                    _type: .evaluation, id: weekNumber * 10 + 2, role: .corrected, status: .scheduled,
                    begin_at: at(3, 210), end_at: at(3, 255), duration_seconds: 2700,
                    project: .init(value1: .init(id: 1331, name: "minishell", slug: "42cursus-minishell")),
                    team: .init(id: weekNumber * 10 + 2, name: "\(login)'s group"),
                    corrected_logins: [login, "student3"], conflicts: [])
                return [
                    .event(event(2, "Study group", place: "Cluster 2", starts: at(3, 90), ends: at(3, 180))),
                    .evaluation(evaluation),
                ]
            }

            /// Friday has three all-day events — one of them runs into Saturday — and a 15-minute slot window.
            var allDay: [Components.Schemas.AgendaItem] {
                [
                    .event(
                        event(3, "Hackathon", color: "#FBE7A6", starts: midnight(4), ends: midnight(6), allDay: true)),
                    .event(event(4, "Rent due", starts: midnight(4), ends: midnight(5), allDay: true)),
                    .event(
                        event(5, "Laundry", color: "#E1EFB5", starts: midnight(4), ends: midnight(5), allDay: true)),
                    slot(day: 4, from: 60, to: 75),
                ]
            }

            var weekend: [Components.Schemas.AgendaItem] {
                [.event(event(6, "Gym", color: "#F4D2EE", starts: at(5, 30), ends: at(5, 90)))]
            }

            /// Fixed times of day, whatever the origin: a class from 06:40 and an event from 22:30 to 23:30.
            var outsideDefaultAxis: [Components.Schemas.AgendaItem] {
                [
                    ._class(
                        Components.Schemas.ClassOccurrence(
                            _type: ._class, item_id: 4, timetable_id: SampleTimetables.currentSetID,
                            title: "Swimming", color: "#BFE9E4", location: "Pool", starts_at: clock(1, 400),
                            ends_at: clock(1, 450))),
                    nightShift(from: 1350, to: 1410),
                ]
            }

            /// Thursday night, in minutes after Thursday's midnight; past 1440 it runs into Friday.
            func nightShift(from: Int, to: Int) -> Components.Schemas.AgendaItem {
                let end = to > TimeRules.minutesPerDay ? clock(4, to - TimeRules.minutesPerDay) : clock(3, to)
                return .event(event(7, "Night shift", color: "#FFDCC2", starts: clock(3, from), ends: end))
            }
        }
    }
#endif
