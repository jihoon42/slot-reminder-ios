import APIClient
import Foundation

/// The agenda on disk (docs/app-ios.md §2, §6): one JSON file per user and week under Application Support, holding
/// the generated `Components.Schemas.Agenda` as `Codable` leaves it. The app shows the file at launch and replaces
/// it when the network answers. Not a secret, but personal: a user's folder goes with the logout.
///
/// Layout: `<root>/u<user id>/<yyyy-MM-dd of the week's Monday>.json`. The date is written in the zone the week was
/// computed in; a file whose `from`/`to` no longer match the requested week (the device changed zone) is a miss.
actor AgendaCache {
    /// Part of the folder name, so a change to what is stored starts from an empty cache.
    static let formatVersion = 1

    enum Failure: Error, Equatable {
        case applicationSupportUnavailable
    }

    let root: URL

    init(root: URL) {
        self.root = root
    }

    /// `Application Support/agenda-v1` in the app's sandbox, created on first use and kept out of iCloud backups
    /// (everything in it comes back from the server).
    static func inApplicationSupport(fileManager: FileManager = .default) throws -> AgendaCache {
        guard
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else {
            throw Failure.applicationSupportUnavailable
        }
        var root = support.appending(path: "agenda-v\(formatVersion)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
        return AgendaCache(root: root)
    }

    /// The stored agenda for the week starting at `weekStart`, or nil when there is none, it cannot be read
    /// (the file is then deleted) or its range is not this week.
    func load(userID: Int64, weekStart: Date, timeZone: TimeZone) -> Components.Schemas.Agenda? {
        let url = fileURL(userID: userID, weekStart: weekStart, timeZone: timeZone)
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let agenda = try? Self.decoder.decode(Components.Schemas.Agenda.self, from: data) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        let week = TimeRules.weekRange(start: weekStart, in: timeZone)
        guard agenda.from == week.lowerBound, agenda.to == week.upperBound else { return nil }
        return agenda
    }

    func save(_ agenda: Components.Schemas.Agenda, userID: Int64, weekStart: Date, timeZone: TimeZone) throws {
        let url = fileURL(userID: userID, weekStart: weekStart, timeZone: timeZone)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Self.encoder.encode(agenda).write(to: url, options: [.atomic])
    }

    /// Deletes the weeks further than `weeks` weeks from `weekStart`, so navigating the grid for months does not
    /// grow the folder forever.
    func prune(userID: Int64, around weekStart: Date, keeping weeks: Int = 8, timeZone: TimeZone) {
        let earliest = TimeRules.localDateKey(
            TimeRules.weekStart(weekStart, offsetBy: -weeks, in: timeZone), in: timeZone)
        let latest = TimeRules.localDateKey(TimeRules.weekStart(weekStart, offsetBy: weeks, in: timeZone), in: timeZone)
        let folder = userFolder(userID)
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return }
        for file in files where file.pathExtension == "json" {
            let key = file.deletingPathExtension().lastPathComponent
            if key < earliest || key > latest {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// Everything stored for one user (logout, account deletion).
    func removeAll(userID: Int64) throws {
        let folder = userFolder(userID)
        guard FileManager.default.fileExists(atPath: folder.path()) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    nonisolated func userFolder(_ userID: Int64) -> URL {
        root.appending(path: "u\(userID)", directoryHint: .isDirectory)
    }

    nonisolated func fileURL(userID: Int64, weekStart: Date, timeZone: TimeZone) -> URL {
        userFolder(userID).appending(path: "\(TimeRules.localDateKey(weekStart, in: timeZone)).json")
    }

    /// Epoch seconds keep the server's instants exact (ISO 8601 would drop fractional seconds).
    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
