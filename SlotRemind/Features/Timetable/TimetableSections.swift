import Foundation

/// Where a timetable set stands against today.
enum TimetablePeriod: Equatable, Hashable, Sendable, CaseIterable {
    /// Today is one of its days.
    case current
    /// It starts after today.
    case upcoming
    /// It ended before today.
    case past
}

/// One section of the Timetable tab's list.
struct TimetableSection: Identifiable, Equatable, Sendable {
    let period: TimetablePeriod
    let sets: [Timetable]

    var id: TimetablePeriod { period }
}

/// The Timetable tab's list (docs/app-ios.md §4): the sets in use today, then the ones to come, then the ones that
/// are over, and the order of a set's classes.
enum TimetableSections {
    /// Both ends of a set's period are days it applies on.
    static func period(of set: Timetable, today: LocalDate) -> TimetablePeriod {
        if today < set.validFrom { return .upcoming }
        if today > set.validTo { return .past }
        return .current
    }

    /// Sections without sets are left out. Sets in use and sets to come are in the order they start; sets that are
    /// over have the one that ended last first.
    static func make(sets: [Timetable], today: LocalDate) -> [TimetableSection] {
        let byPeriod = Dictionary(grouping: sets) { period(of: $0, today: today) }
        return TimetablePeriod.allCases.compactMap { period in
            guard let sets = byPeriod[period], !sets.isEmpty else { return nil }
            return TimetableSection(period: period, sets: sets.sorted { ordered($0, $1, in: period) })
        }
    }

    private static func ordered(_ lhs: Timetable, _ rhs: Timetable, in period: TimetablePeriod) -> Bool {
        switch period {
        case .current, .upcoming: (lhs.validFrom, lhs.id) < (rhs.validFrom, rhs.id)
        case .past: (lhs.validTo, lhs.id) > (rhs.validTo, rhs.id)
        }
    }

    /// A set's classes as its screen lists them: by the first cell of the week — the day, then the start — and by
    /// id where two start together. A class without cells, which the server does not allow, comes last.
    static func sortedItems(_ items: [TimetableItem]) -> [TimetableItem] {
        items.sorted { lhs, rhs in
            let left = firstCellKey(lhs)
            let right = firstCellKey(rhs)
            return left != right ? left < right : lhs.id < rhs.id
        }
    }

    private static func firstCellKey(_ item: TimetableItem) -> (Int, Int) {
        item.cells.map { ($0.time.weekday, $0.time.startMinute) }.min { $0 < $1 } ?? (Int.max, Int.max)
    }
}
