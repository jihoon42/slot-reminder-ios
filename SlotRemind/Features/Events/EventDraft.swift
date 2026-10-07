import Foundation

/// A personal event while the editor has it (docs/app-ios.md §4, §5.4): what the fields hold as they are typed,
/// both ways of saying when it is, and what all of it comes to when it is sent.
///
/// A timed event is two instants, picked in the device's zone. An all-day event is two days, the first and the
/// last, and goes to the server as the midnights that bound them in the zone the server keeps for the user — not
/// the device's: the server accepts nothing but its own zone's midnights. Both are kept while the switch is
/// turned, so turning all-day on and off again loses neither the days nor the times.
struct EventDraft: Equatable, Sendable {
    /// The spec's `maxLength` values: counted in Unicode scalars, as JSON Schema counts, on the trimmed text.
    static let maxTitleLength = 200
    static let maxLocationLength = 200
    static let maxMemoLength = 2000
    /// How long a new event is.
    static let defaultDuration: TimeInterval = 3600
    /// The times an all-day event gets when it is turned into a timed one: 09:00 on its first day to 10:00 on
    /// its last.
    static let defaultStartMinute = 9 * 60
    static let defaultEndMinute = 10 * 60

    var title: String
    var isAllDay: Bool
    /// The timed bounds: instants, shown in the device's zone. Kept while all-day is on.
    var start: Date
    var end: Date
    /// The all-day bounds: days, both included. Kept while all-day is off.
    var firstDay: LocalDate
    var lastDay: LocalDate
    var location: String
    var memo: String
    var color: ColorChoice

    /// A new timed event from `start` for an hour, in `timeZone` — the device's.
    init(newFrom start: Date, timeZone: TimeZone) {
        title = ""
        isAllDay = false
        self.start = start
        end = start.addingTimeInterval(Self.defaultDuration)
        firstDay = LocalDate(start, in: timeZone)
        lastDay = Self.lastDay(ofTimedEventEnding: end, after: firstDay, in: timeZone)
        location = ""
        memo = ""
        color = .standard
    }

    /// An event as the server has it. The days of an all-day event are read in `allDayZone`, the server's zone,
    /// where its bounds are midnights; its times, should it become a timed event, are the defaults on those days
    /// in `timeZone`, the device's.
    init(_ event: PersonalEvent, timeZone: TimeZone, allDayZone: TimeZone) {
        title = event.title
        isAllDay = event.isAllDay
        location = event.location ?? ""
        memo = event.memo ?? ""
        color = ColorChoice(hex: event.color)
        if event.isAllDay {
            firstDay = LocalDate(event.startsAt, in: allDayZone)
            lastDay = Self.lastDay(ofTimedEventEnding: event.endsAt, after: firstDay, in: allDayZone)
            start = Self.instant(on: firstDay, minute: Self.defaultStartMinute, in: timeZone)
            end = Self.instant(on: lastDay, minute: Self.defaultEndMinute, in: timeZone)
        } else {
            start = event.startsAt
            end = event.endsAt
            firstDay = LocalDate(event.startsAt, in: timeZone)
            lastDay = Self.lastDay(ofTimedEventEnding: event.endsAt, after: firstDay, in: timeZone)
        }
    }

    // MARK: - The two ways of saying when

    /// Turns the all-day switch, keeping the dates: on, the days become the ones the times fall on; off, the
    /// times move onto the days, at the hours they had. An end that would not come after the start — the days
    /// were brought together — is put an hour after it.
    mutating func setAllDay(_ on: Bool, timeZone: TimeZone) {
        guard on != isAllDay else { return }
        isAllDay = on
        if on {
            firstDay = LocalDate(start, in: timeZone)
            lastDay = Self.lastDay(ofTimedEventEnding: end, after: firstDay, in: timeZone)
        } else {
            let startMinute = TimeRules.wallClockMinutes(start, in: timeZone)
            let endMinute = TimeRules.wallClockMinutes(end, in: timeZone)
            start = Self.instant(on: firstDay, minute: startMinute, in: timeZone)
            end = Self.instant(on: lastDay, minute: endMinute, in: timeZone)
            if end <= start {
                end = start.addingTimeInterval(Self.defaultDuration)
            }
        }
    }

    /// Moves the start, taking the end along so that the event stays as long as it was.
    mutating func moveStart(to newStart: Date) {
        let duration = end.timeIntervalSince(start)
        start = newStart
        end = newStart.addingTimeInterval(max(duration, 0))
    }

    /// Moves the first day, taking the last day along when it would be left behind.
    mutating func moveFirstDay(to day: LocalDate) {
        firstDay = day
        if lastDay < day {
            lastDay = day
        }
    }

    /// The day a timed event's last moment falls on — its end less a second, so that an end at midnight is still
    /// the day before — and never before `first`.
    static func lastDay(ofTimedEventEnding end: Date, after first: LocalDate, in timeZone: TimeZone) -> LocalDate {
        max(first, LocalDate(end.addingTimeInterval(-1), in: timeZone))
    }

    /// `minute` after midnight on `day` in `timeZone`; what follows it where a clock change skips the time.
    static func instant(on day: LocalDate, minute: Int, in timeZone: TimeZone) -> Date {
        let midnight = day.startOfDay(in: timeZone)
        return TimeRules.calendar(in: timeZone)
            .date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: midnight) ?? midnight
    }

    // MARK: - What is sent

    /// Whether the fields hold something else than `other`'s: what "Cancel" would throw away. Only the bounds in
    /// use count — the ones the switch hides are a convenience, not a change.
    func differs(from other: EventDraft) -> Bool {
        if title != other.title || isAllDay != other.isAllDay || location != other.location || memo != other.memo
            || color != other.color
        {
            return true
        }
        if isAllDay {
            return firstDay != other.firstDay || lastDay != other.lastDay
        }
        return start != other.start || end != other.end
    }

    /// The event as the server takes it: texts trimmed as the server trims them, an empty one left out; a timed
    /// event's instants to the minute; an all-day event's days as the midnights that bound them in `allDayZone`,
    /// the zone the server keeps for the user.
    func input(allDayZone: TimeZone) -> PersonalEventInput {
        let bounds: (start: Date, end: Date)
        if isAllDay {
            bounds = (firstDay.startOfDay(in: allDayZone), lastDay.adding(days: 1).startOfDay(in: allDayZone))
        } else {
            bounds = (Self.toTheMinute(start), Self.toTheMinute(end))
        }
        return PersonalEventInput(
            title: TimetableItemDraft.trimmed(title) ?? "",
            startsAt: bounds.start,
            endsAt: bounds.end,
            isAllDay: isAllDay,
            location: TimetableItemDraft.trimmed(location),
            memo: TimetableItemDraft.trimmed(memo),
            color: color.hex)
    }

    /// What can be told is wrong before the server is asked: no title, a text longer than the spec allows, an end
    /// that is not after the start, a last day before the first.
    var localErrors: EventFormErrors {
        var errors = EventFormErrors()
        let title = TimetableItemDraft.trimmed(title) ?? ""
        if title.isEmpty {
            errors.title = .titleMissing
        } else if title.unicodeScalars.count > Self.maxTitleLength {
            errors.title = .titleTooLong
        }
        if isAllDay {
            if lastDay < firstDay {
                errors.time = [.periodReversed]
            }
        } else if Self.toTheMinute(end) <= Self.toTheMinute(start) {
            errors.time = [.endNotAfterStart]
        }
        if let location = TimetableItemDraft.trimmed(location), location.unicodeScalars.count > Self.maxLocationLength {
            errors.location = .locationTooLong
        }
        if let memo = TimetableItemDraft.trimmed(memo), memo.unicodeScalars.count > Self.maxMemoLength {
            errors.memo = .memoTooLong
        }
        return errors
    }

    /// A date picker keeps the seconds of what it was given; the server is told whole minutes.
    static func toTheMinute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}
