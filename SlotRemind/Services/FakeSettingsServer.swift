#if DEBUG
    import APIClient
    import Foundation

    /// The notification settings of one account on the `-uiTesting` server (docs/app-ios.md §9), kept in memory
    /// with the server's rules (`notifications.go`): a PUT replaces the row, a missing boolean is false, leads are
    /// checked, deduplicated and sorted descending, the digest minute and the quiet hours are checked.
    struct FakeSettingsServer: Sendable {
        typealias Settings = Components.Schemas.NotificationSettings

        /// Why a PUT was refused: 400 with these `details`.
        struct Rejection: Error, Equatable {
            let details: [String: String]
        }

        /// What the generated decoder would insist on, taken loosely: the server's decoder does not enforce the
        /// required list either, and a boolean left out counts as off.
        private struct Body: Decodable {
            var eval_reminder_leads: [Int]?
            var slot_reminder_leads: [Int]?
            var notify_eval_created: Bool?
            var notify_eval_cancelled: Bool?
            var notify_conflict: Bool?
            var daily_digest_minute: Int?
            var quiet_hours: Components.Schemas.QuietHours?
        }

        private(set) var settings: Settings = NotificationSettings.defaults.schema

        /// `PUT /me/settings` with `data` as the body: what is stored, in its canonical form.
        mutating func replace(_ data: Data) throws -> Settings {
            let body: Body
            do {
                body = try JSONDecoder().decode(Body.self, from: data)
            } catch {
                throw Rejection(details: ["body": "invalid JSON body"])
            }
            let replaced = try Self.validated(body)
            settings = replaced
            return replaced
        }

        private static func validated(_ body: Body) throws -> Settings {
            var details: [String: String] = [:]
            func leads(_ name: String, _ values: [Int]?) -> [Int] {
                let values = values ?? []
                if values.count > LeadMinutes.maxCount {
                    details[name] = "at most \(LeadMinutes.maxCount) entries"
                    return []
                }
                if values.contains(where: { !LeadMinutes.range.contains($0) }) {
                    details[name] =
                        "each entry must be between \(LeadMinutes.range.lowerBound) and \(LeadMinutes.range.upperBound) minutes"
                    return []
                }
                return LeadMinutes.normalized(values)
            }
            let evaluationLeads = leads("eval_reminder_leads", body.eval_reminder_leads)
            let slotLeads = leads("slot_reminder_leads", body.slot_reminder_leads)
            if let minute = body.daily_digest_minute, !QuietHours.minuteRange.contains(minute) {
                details["daily_digest_minute"] = "must be between 0 and 1439"
            }
            var quietHours: Settings.quiet_hoursPayload?
            if let hours = body.quiet_hours {
                let span = QuietHours(startMinute: hours.start_minute, endMinute: hours.end_minute)
                if !QuietHours.minuteRange.contains(span.startMinute)
                    || !QuietHours.minuteRange.contains(span.endMinute)
                {
                    details["quiet_hours"] = "minutes must be between 0 and 1439"
                } else if span.startMinute == span.endMinute {
                    details["quiet_hours"] = "start and end must differ (omit quiet_hours to turn it off)"
                } else {
                    quietHours = .init(value1: hours)
                }
            }
            guard details.isEmpty else { throw Rejection(details: details) }
            return Settings(
                eval_reminder_leads: evaluationLeads, slot_reminder_leads: slotLeads,
                notify_eval_created: body.notify_eval_created ?? false,
                notify_eval_cancelled: body.notify_eval_cancelled ?? false,
                notify_conflict: body.notify_conflict ?? false,
                daily_digest_minute: body.daily_digest_minute, quiet_hours: quietHours)
        }
    }

    /// The ICS feeds of one account on the `-uiTesting` server (docs/app-ios.md §9), kept in memory with the
    /// server's rules (`feeds.go`): a new feed gets a random token whose URL is answered once and never kept, at
    /// most twenty are active, and a revoked one is gone from the list.
    struct FakeFeedServer: Sendable {
        typealias Feed = Components.Schemas.Feed
        typealias Input = Components.Schemas.FeedInput

        /// Why a write was refused, as the server would answer it.
        enum Rejection: Error, Equatable {
            /// 404.
            case notFound
            /// 400 with these `details`.
            case validation([String: String])
        }

        static let maxActive = 20
        /// Where the real server's URLs point: `PUBLIC_BASE_URL/v1/feeds/<token>.ics`.
        static let baseURL = "https://uitest.invalid/v1/feeds/"

        private(set) var feeds: [Feed] = []
        private var nextID: Int64 = 1

        /// `POST /me/feeds`: the feed and its URL, which is not kept.
        mutating func create(_ input: Input?, now: Date) throws -> (feed: Feed, url: String) {
            guard feeds.count < Self.maxActive else {
                throw Rejection.validation([
                    "feeds": "at most \(Self.maxActive) active feeds; revoke one first"
                ])
            }
            let feed = Feed(
                value1: .init(
                    include_evaluations: input?.include_evaluations ?? true,
                    include_slots: input?.include_slots ?? true,
                    include_timetable: input?.include_timetable ?? false,
                    include_personal: input?.include_personal ?? false),
                value2: .init(id: nextID, created_at: now, last_fetched_at: nil))
            nextID += 1
            feeds.append(feed)
            return (feed, Self.baseURL + Self.token() + ".ics")
        }

        mutating func revoke(id: Int64) throws {
            guard let index = feeds.firstIndex(where: { $0.value2.id == id }) else { throw Rejection.notFound }
            feeds.remove(at: index)
        }

        /// 32 random bytes as base64url, as `auth.NewSecret` makes them.
        private static func token() -> String {
            var bytes = [UInt8](repeating: 0, count: 32)
            for index in bytes.indices {
                bytes[index] = UInt8.random(in: .min ... .max)
            }
            return Data(bytes).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
    }
#endif
