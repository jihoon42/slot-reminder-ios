import Foundation

/// Which of the exams the server lists the Home tab shows (docs/app-ios.md §4 "Home"): the ones not over at `now` —
/// under way or ahead — by start, each once. An exam that has ended is history, not something to prepare for.
enum ExamSelection {
    static func upcoming(_ exams: [Exam], now: Date) -> [Exam] {
        var seen = Set<Int64>()
        return exams.filter { $0.endAt > now && seen.insert($0.id).inserted }.sorted { lhs, rhs in
            lhs.beginAt != rhs.beginAt ? lhs.beginAt < rhs.beginAt : lhs.id < rhs.id
        }
    }
}
