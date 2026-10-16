#if DEBUG
    import APIClient
    import Foundation

    /// A made-up week, the one fixture behind everything that runs without a server (docs/app-ios.md §9): the
    /// `-uiTesting` server answers with it, previews draw it and tests read it. It is built from the spec's types,
    /// so what it holds is what the server could send; logins are invented.
    ///
    /// Every week has the same pattern, so there is always something upcoming and any week the grid moves to has
    /// content. The pattern hangs on an origin hour rather than fixed times of day: the server picks the hour after
    /// the current one (`originHour(now:timeZone:)`), so whenever the app is started the pattern is about an hour
    /// ahead — on the first screen in the daytime, and with its slot windows still whole (docs/app-ios.md §9).
    ///
    /// The classes are not part of the pattern: they are the occurrences of timetable sets (`SampleTimetables`, or
    /// the sets the `-uiTesting` server holds after the Timetable tab changed them). The events are the pattern's
    /// until the `-uiTesting` server has seeded them into its memory (`FakeEventServer`), where the event editor
    /// writes them. The evaluations and slot windows get the classes and events they overlap as conflicts, as the
    /// server computes them (`schedule.Conflicts`).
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
            /// A class from 06:40 and an event until 23:30: items at the edges of the day.
            case dayEdges
            /// An event from 23:00 to 00:30: cut in two at midnight.
            case pastMidnight
        }

        /// The hours the pattern may hang on: its last item ends 4 h 15 min later, by 23:15 at the latest.
        static let originHours = 8...19

        /// The logins of the two accounts the `-uiTesting` server knows: the reviewer's demo account and a regular
        /// student. Invented, like every login in the pattern.
        static let demoLogin = "demo"
        static let studentLogin = "student1"

        /// The hour to hang the pattern on: the hour after the current one, kept within `originHours`. An hour
        /// ahead because an open slot window loses the part that has begun (docs/app-ios.md §4): the pattern's
        /// windows start half an hour or more past the origin, so for half an hour after launch none of them is
        /// cut and the smoke test and the screenshots see whole windows. From 20:00 the origin stays at 19 — the
        /// pattern has to end before midnight — and today's windows can be cut; the windows of the days before
        /// today are gone whatever the hour, which is why the smoke test looks at next week's.
        static func originHour(now: Date, timeZone: TimeZone) -> Int {
            let hour = TimeRules.wallClockMinutes(now, in: timeZone) / 60
            return min(max(hour + 1, originHours.lowerBound), originHours.upperBound)
        }

        /// `getAgenda` for `[from, to)`: the pattern of every week the range touches, cut to the range, in the
        /// server's order (start, then class, event, evaluation, slot window).
        ///
        /// - Parameters:
        ///   - login: whose agenda it is: the evaluations name this login as the user.
        ///   - lastSyncAt: when 42 was last read for this user; nil for the demo account, which has no sync.
        ///   - timetables: the sets whose cells become the classes; the sample sets as of `now` when nil.
        ///   - events: the events touching the range — the `-uiTesting` server's memory; the pattern's when nil.
        static func agenda(
            from: Date, to: Date, now: Date, originHour: Int, timeZone: TimeZone, variant: Variant = .full,
            login: String = demoLogin, lastSyncAt: Date?, timetables: [Components.Schemas.Timetable]? = nil,
            events: [Components.Schemas.PersonalEvent]? = nil
        ) -> Components.Schemas.Agenda {
            let sets = timetables ?? SampleTimetables.sets(now: now, originHour: originHour, timeZone: timeZone)
            var items: [Components.Schemas.AgendaItem] = []
            var patternEvents: [Components.Schemas.PersonalEvent] = []
            var weekStart = TimeRules.weekStart(containing: from, in: timeZone)
            while weekStart < to {
                let pieces = pieces(
                    start: weekStart, originHour: originHour, timeZone: timeZone, variant: variant, login: login,
                    timetables: sets)
                items += pieces.items
                patternEvents += pieces.events
                weekStart = TimeRules.weekStart(weekStart, offsetBy: 1, in: timeZone)
            }
            items += (events ?? patternEvents).map { .event($0) }
            items = ordered(withConflicts(items)).filter { item in
                let bounds = AgendaStore.bounds(of: item)
                return bounds.start < to && bounds.end > from
            }
            return Components.Schemas.Agenda(
                from: from, to: to, generated_at: now, last_sync_at: lastSyncAt, items: items)
        }

        /// The pattern's events of one week, as the `-uiTesting` server seeds them: the all-day ones bounded by
        /// midnights of `allDayZone` — the account's zone on the server — as the real server stores them.
        static func events(
            weekStart: Date, originHour: Int, timeZone: TimeZone, allDayZone: TimeZone
        ) -> [Components.Schemas.PersonalEvent] {
            Pattern(weekStart: weekStart, originHour: originHour, timeZone: timeZone, allDayZone: allDayZone).events
        }

        /// One week of the pattern as the screens' own type, for previews and tests.
        static func items(
            _ variant: Variant = .full, weekStart: Date, originHour: Int = 9, timeZone: TimeZone,
            login: String = demoLogin
        ) -> [AgendaItem] {
            week(start: weekStart, originHour: originHour, timeZone: timeZone, variant: variant, login: login)
                .map(AgendaItem.init)
        }

        /// The week's number, which the ids of its evaluations and events hang on, as the server's would change
        /// from week to week.
        static func weekNumber(of weekStart: Date) -> Int64 {
            Int64((weekStart.timeIntervalSince1970 / 604_800).rounded())
        }

        /// The id of an evaluation of the week: 1 is Monday's (the user evaluates), 2 Thursday's (the user is
        /// evaluated). What a notification of the fake server points at.
        static func evaluationID(weekStart: Date, ordinal: Int64) -> Int64 {
            weekNumber(of: weekStart) * 10 + ordinal
        }

        /// Tuesday's open slot window of the week, three to four hours past the origin: what the `-uiTesting`
        /// server's slot reminder points at.
        static func tuesdayWindow(weekStart: Date, originHour: Int, timeZone: TimeZone) -> (begin: Date, end: Date) {
            let pattern = Pattern(weekStart: weekStart, originHour: originHour, timeZone: timeZone)
            return (pattern.at(1, 180), pattern.at(1, 240))
        }

        /// Friday's 15-minute slot window of the week, an hour past the origin: the one left open during the sample
        /// exam (`SampleExams`), which the `-uiTesting` server's exam_slot_open notice points at.
        static func fridaySlot(weekStart: Date, originHour: Int, timeZone: TimeZone) -> (begin: Date, end: Date) {
            let pattern = Pattern(weekStart: weekStart, originHour: originHour, timeZone: timeZone)
            return (pattern.at(4, 60), pattern.at(4, 75))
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

        /// - Parameters:
        ///   - timetables: the sets whose cells become the week's classes; the sample sets as of the week itself
        ///     when nil — what previews and tests of one week mean.
        ///   - events: the week's events; the pattern's own when nil.
        static func week(
            start weekStart: Date, originHour: Int, timeZone: TimeZone, variant: Variant, login: String = demoLogin,
            timetables: [Components.Schemas.Timetable]? = nil, events: [Components.Schemas.PersonalEvent]? = nil
        ) -> [Components.Schemas.AgendaItem] {
            let pieces = pieces(
                start: weekStart, originHour: originHour, timeZone: timeZone, variant: variant, login: login,
                timetables: timetables)
            return ordered(withConflicts(pieces.items + (events ?? pieces.events).map { .event($0) }))
        }

        /// One week of a variant before its conflicts are known: the classes, evaluations and slot windows, and —
        /// apart, so that the server's memory can stand in for them — the pattern's events.
        private static func pieces(
            start weekStart: Date, originHour: Int, timeZone: TimeZone, variant: Variant, login: String,
            timetables: [Components.Schemas.Timetable]?
        ) -> (items: [Components.Schemas.AgendaItem], events: [Components.Schemas.PersonalEvent]) {
            let pattern = Pattern(weekStart: weekStart, originHour: originHour, timeZone: timeZone, login: login)
            let sets = timetables ?? SampleTimetables.sets(now: weekStart, originHour: originHour, timeZone: timeZone)
            let classes = SampleTimetables.occurrences(
                of: sets, from: weekStart, to: TimeRules.weekStart(weekStart, offsetBy: 1, in: timeZone),
                timeZone: timeZone)
            /// The classes on some days of the week, 0 = Monday.
            func lessons(_ days: Set<Int>) -> [Components.Schemas.AgendaItem] {
                classes.filter { days.contains(pattern.dayIndex(of: $0.starts_at)) }.map { ._class($0) }
            }
            switch variant {
            case .full:
                return (
                    lessons(Set(0...6)) + [
                        pattern.mondayEvaluation, pattern.tuesdayWindow, pattern.wednesdaySlot,
                        pattern.thursdayEvaluation, pattern.fridaySlot,
                    ],
                    pattern.events
                )
            case .empty:
                return ([], [])
            case .slotWindowsOnly:
                return ([pattern.slot(day: 2, from: 30, to: 90), pattern.slot(day: 4, from: 60, to: 75)], [])
            case .evaluations:
                return (
                    lessons([2, 3]) + [pattern.wednesdaySlot, pattern.thursdayEvaluation], [pattern.studyGroup]
                )
            case .conflicts:
                return (lessons([0]) + [pattern.mondayEvaluation, pattern.tuesdayWindow], [pattern.dentist])
            case .allDay:
                return (
                    [pattern.fridaySlot, pattern.slot(day: 2, from: 30, to: 90)],
                    [pattern.hackathon, pattern.rentDue, pattern.laundry]
                )
            case .dayEdges:
                return (
                    lessons([2]) + [pattern.wednesdaySlot, pattern.swimming], [pattern.nightShift(from: 1350, to: 1410)]
                )
            case .pastMidnight:
                return (lessons([2]) + [pattern.wednesdaySlot], [pattern.nightShift(from: 1380, to: 1470)])
            }
        }

        /// Every evaluation and slot window with the classes and events among `items` that it overlaps, as the
        /// server computes them (`schedule.Conflicts`): by start, a class before an event, then by id. Half-open,
        /// as there: what ends when the item begins is no conflict. All-day events never are one (`schedule.Collides`,
        /// data-model.md §6): they stay in the agenda and out of `conflicts`.
        static func withConflicts(_ items: [Components.Schemas.AgendaItem]) -> [Components.Schemas.AgendaItem] {
            let candidates = conflictCandidates(among: items)
            return items.map { item in
                switch item {
                case .evaluation(var evaluation):
                    evaluation.conflicts = conflicts(
                        from: evaluation.begin_at, to: evaluation.end_at, candidates: candidates)
                    return .evaluation(evaluation)
                case .slot_window(var window):
                    window.conflicts = conflicts(from: window.begin_at, to: window.end_at, candidates: candidates)
                    return .slot_window(window)
                case ._class, .event:
                    return item
                }
            }
        }

        /// The classes and events among `items` overlapping `[begin, end)`, as `withConflicts` gives them to the
        /// 42 items — and `SampleExams` to the exams.
        static func conflicts(
            from begin: Date, to end: Date, among items: [Components.Schemas.AgendaItem]
        ) -> [Components.Schemas.ConflictRef] {
            conflicts(from: begin, to: end, candidates: conflictCandidates(among: items))
        }

        /// What can be a conflict: the classes, and the events that are not all-day.
        private static func conflictCandidates(
            among items: [Components.Schemas.AgendaItem]
        ) -> [Components.Schemas.ConflictRef] {
            var candidates: [Components.Schemas.ConflictRef] = []
            for item in items {
                switch item {
                case ._class(let occurrence):
                    candidates.append(
                        .init(
                            _type: ._class, id: occurrence.item_id, title: occurrence.title,
                            starts_at: occurrence.starts_at, ends_at: occurrence.ends_at))
                case .event(let event) where event.all_day:
                    break
                case .event(let event):
                    candidates.append(
                        .init(
                            _type: .event, id: event.id, title: event.title, starts_at: event.starts_at,
                            ends_at: event.ends_at))
                case .evaluation, .slot_window:
                    break
                }
            }
            return candidates
        }

        private static func conflicts(
            from begin: Date, to end: Date, candidates: [Components.Schemas.ConflictRef]
        ) -> [Components.Schemas.ConflictRef] {
            candidates.filter { $0.starts_at < end && begin < $0.ends_at }.sorted { lhs, rhs in
                if lhs.starts_at != rhs.starts_at { return lhs.starts_at < rhs.starts_at }
                if lhs._type != rhs._type { return lhs._type == ._class }
                return (lhs.id ?? 0) < (rhs.id ?? 0)
            }
        }

        /// The server's order: start, then class, event, evaluation, slot window.
        private static func ordered(_ items: [Components.Schemas.AgendaItem]) -> [Components.Schemas.AgendaItem] {
            items.sorted { lhs, rhs in
                let left = AgendaStore.bounds(of: lhs).start
                let right = AgendaStore.bounds(of: rhs).start
                return left != right ? left < right : rank(lhs) < rank(rhs)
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
            /// Where the all-day events have their midnights: the account's zone on the server (data-model.md
            /// §3.3), the device's unless said otherwise.
            var allDayZone: TimeZone
            /// The user's own login, where the evaluations name them.
            let login: String

            init(
                weekStart: Date, originHour: Int, timeZone: TimeZone, allDayZone: TimeZone? = nil,
                login: String = demoLogin
            ) {
                self.weekStart = weekStart
                self.originHour = originHour
                self.timeZone = timeZone
                self.allDayZone = allDayZone ?? timeZone
                self.login = login
            }

            /// Ids change from week to week, as the server's would.
            private var weekNumber: Int64 { SampleAgenda.weekNumber(of: weekStart) }

            func midnight(_ day: Int) -> Date {
                TimeRules.day(weekStart, offsetBy: day, in: timeZone)
            }

            /// The midnight that begins the same calendar day in the all-day zone.
            func allDayMidnight(_ day: Int) -> Date {
                LocalDate(midnight(day), in: timeZone).startOfDay(in: allDayZone)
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

            // MARK: 42 items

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

            /// Tuesday: a slot window left open over the second half of the dentist appointment.
            var tuesdayWindow: Components.Schemas.AgendaItem {
                slot(day: 1, from: 180, to: 240)
            }

            /// Wednesday: an open slot window, before the class without a colour.
            var wednesdaySlot: Components.Schemas.AgendaItem {
                slot(day: 2, from: 30, to: 90)
            }

            /// Thursday: the user's own project is evaluated by someone 42 does not name yet.
            var thursdayEvaluation: Components.Schemas.AgendaItem {
                .evaluation(
                    Components.Schemas.Evaluation(
                        _type: .evaluation, id: weekNumber * 10 + 2, role: .corrected, status: .scheduled,
                        begin_at: at(3, 210), end_at: at(3, 255), duration_seconds: 2700,
                        project: .init(value1: .init(id: 1331, name: "minishell", slug: "42cursus-minishell")),
                        team: .init(id: weekNumber * 10 + 2, name: "\(login)'s group"),
                        corrected_logins: [login, "student3"], conflicts: []))
            }

            /// Friday: a 15-minute slot window.
            var fridaySlot: Components.Schemas.AgendaItem {
                slot(day: 4, from: 60, to: 75)
            }

            /// A class from 06:40, whatever the origin: the earliest block of any sample week.
            var swimming: Components.Schemas.AgendaItem {
                ._class(
                    Components.Schemas.ClassOccurrence(
                        _type: ._class, item_id: 4, timetable_id: SampleTimetables.currentSetID,
                        title: "Swimming", color: "#BFE9E4", location: "Pool", starts_at: clock(1, 400),
                        ends_at: clock(1, 450)))
            }

            // MARK: Events

            /// Tuesday: a dentist appointment, under the second half of which a slot window is left open.
            var dentist: Components.Schemas.PersonalEvent {
                event(1, "Dentist", color: "#FBD5DC", memo: "Check-up", starts: at(1, 150), ends: at(1, 240))
            }

            /// Thursday: an event beside the morning's class (two lanes).
            var studyGroup: Components.Schemas.PersonalEvent {
                event(2, "Study group", place: "Cluster 2", starts: at(3, 90), ends: at(3, 180))
            }

            /// Friday has three all-day events; this one runs into Saturday.
            var hackathon: Components.Schemas.PersonalEvent {
                event(
                    3, "Hackathon", color: "#FBE7A6", starts: allDayMidnight(4), ends: allDayMidnight(6), allDay: true)
            }

            var rentDue: Components.Schemas.PersonalEvent {
                event(4, "Rent due", starts: allDayMidnight(4), ends: allDayMidnight(5), allDay: true)
            }

            var laundry: Components.Schemas.PersonalEvent {
                event(5, "Laundry", color: "#E1EFB5", starts: allDayMidnight(4), ends: allDayMidnight(5), allDay: true)
            }

            /// Saturday morning.
            var gym: Components.Schemas.PersonalEvent {
                event(6, "Gym", color: "#F4D2EE", starts: at(5, 30), ends: at(5, 90))
            }

            /// Every event of the full week, in the order of their ids.
            var events: [Components.Schemas.PersonalEvent] {
                [dentist, studyGroup, hackathon, rentDue, laundry, gym]
            }

            /// Thursday night, in minutes after Thursday's midnight; past 1440 it runs into Friday. Fixed times of
            /// day, whatever the origin.
            func nightShift(from: Int, to: Int) -> Components.Schemas.PersonalEvent {
                let end = to > TimeRules.minutesPerDay ? clock(4, to - TimeRules.minutesPerDay) : clock(3, to)
                return event(7, "Night shift", color: "#FFDCC2", starts: clock(3, from), ends: end)
            }
        }
    }
#endif
