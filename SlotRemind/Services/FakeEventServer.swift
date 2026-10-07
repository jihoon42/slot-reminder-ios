#if DEBUG
    import APIClient
    import Foundation

    /// The personal events of one account on the `-uiTesting` server (docs/app-ios.md §9), kept in memory with the
    /// server's rules (`events.go`): what a write must look like, and that an all-day event is bounded by midnights
    /// of the account's zone — not the device's. The sample week's events are seeded week by week as the agenda is
    /// first asked for them, so any week the grid moves to has them and a write to one of them sticks.
    struct FakeEventServer: Sendable {
        typealias Event = Components.Schemas.PersonalEvent
        typealias Input = Components.Schemas.PersonalEventInput

        /// Why a write was refused, as the server would answer it.
        enum Rejection: Error, Equatable {
            /// 404.
            case notFound
            /// 400 with these `details`: the field, and the server's words, which the app does not show.
            case validation([String: String])
        }

        private(set) var events: [Event] = []
        private var seededWeeks: Set<Date> = []
        /// Ids of what is created here, well above the sample's.
        private var nextID: Int64 = 5000
        /// The hour the sample week hangs on.
        let originHour: Int
        /// The device's zone, which the sample week is laid out in.
        let timeZone: TimeZone
        /// The account's zone on the server when the events were seeded: where the sample's all-day events have
        /// their midnights, as the real server would have stored them.
        let allDayZone: TimeZone

        init(originHour: Int, timeZone: TimeZone, allDayZone: TimeZone) {
            self.originHour = originHour
            self.timeZone = timeZone
            self.allDayZone = allDayZone
        }

        /// The events touching `[from, to)`, in the server's order; the sample's events of any week in the range
        /// are seeded on first sight.
        mutating func events(from: Date, to: Date) -> [Event] {
            var weekStart = TimeRules.weekStart(containing: from, in: timeZone)
            while weekStart < to {
                if seededWeeks.insert(weekStart).inserted {
                    events += SampleAgenda.events(
                        weekStart: weekStart, originHour: originHour, timeZone: timeZone, allDayZone: allDayZone)
                }
                weekStart = TimeRules.weekStart(weekStart, offsetBy: 1, in: timeZone)
            }
            return events.filter { $0.starts_at < to && $0.ends_at > from }
                .sorted { ($0.starts_at, $0.id) < ($1.starts_at, $1.id) }
        }

        /// - Parameter zone: the account's zone now, which an all-day event's bounds are checked against.
        mutating func create(_ input: Input, zone: TimeZone) throws -> Event {
            let event = try Self.event(try Self.validated(input, zone: zone), id: nextID)
            nextID += 1
            events.append(event)
            return event
        }

        /// The whole event is replaced, as the server's PATCH does.
        mutating func update(id: Int64, _ input: Input, zone: TimeZone) throws -> Event {
            guard let index = events.firstIndex(where: { $0.id == id }) else { throw Rejection.notFound }
            let event = try Self.event(try Self.validated(input, zone: zone), id: id)
            events[index] = event
            return event
        }

        mutating func delete(id: Int64) throws {
            guard let index = events.firstIndex(where: { $0.id == id }) else { throw Rejection.notFound }
            events.remove(at: index)
        }

        // MARK: - Validation

        /// `eventInput` of the server, with its keys: a title of 1 to 200 characters once trimmed, an end after the
        /// start, bounds on local midnights of `zone` when all-day, texts trimmed with an empty one null, lengths
        /// in characters, a colour that is `#RRGGBB`.
        static func validated(_ input: Input, zone: TimeZone) throws -> Input {
            var details: [String: String] = [:]
            func bounded(_ text: String?, _ limit: Int, _ key: String) -> String? {
                guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                    return nil
                }
                if text.unicodeScalars.count > limit {
                    details[key] = "at most \(limit) characters"
                    return nil
                }
                return text
            }

            let title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty || title.unicodeScalars.count > EventDraft.maxTitleLength {
                details["title"] = "must be 1 to 200 characters"
            }
            if input.ends_at <= input.starts_at {
                details["ends_at"] = "must be after starts_at"
            }
            let isAllDay = input.all_day ?? false
            if isAllDay, details.isEmpty,
                !isMidnight(input.starts_at, in: zone) || !isMidnight(input.ends_at, in: zone)
            {
                details["all_day"] = "an all-day event must start and end at local midnight (\(zone.identifier))"
            }
            let location = bounded(input.location, EventDraft.maxLocationLength, "location")
            let memo = bounded(input.memo, EventDraft.maxMemoLength, "memo")
            var color = input.color?.trimmingCharacters(in: .whitespacesAndNewlines)
            if color?.isEmpty == true {
                color = nil
            }
            if let hex = color, Token.RGB(hex: hex) == nil {
                details["color"] = "must look like #RRGGBB"
                color = nil
            }
            guard details.isEmpty else { throw Rejection.validation(details) }
            return Input(
                title: title, starts_at: input.starts_at, ends_at: input.ends_at, all_day: isAllDay,
                location: location, memo: memo, color: color)
        }

        /// `localMidnight` of the server: 00:00:00 in `zone`.
        static func isMidnight(_ date: Date, in zone: TimeZone) -> Bool {
            let components = TimeRules.calendar(in: zone).dateComponents([.hour, .minute, .second], from: date)
            return components.hour == 0 && components.minute == 0 && components.second == 0
        }

        private static func event(_ input: Input, id: Int64) throws -> Event {
            Event(
                _type: .event, id: id, title: input.title, starts_at: input.starts_at, ends_at: input.ends_at,
                all_day: input.all_day ?? false, location: input.location, memo: input.memo, color: input.color)
        }
    }
#endif
