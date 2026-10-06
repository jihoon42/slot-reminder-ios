import Foundation
import Observation

/// The time zone banners the user answered "Keep" to (docs/app-ios.md §4), as pairs of the device's zone and the
/// server's. Kept for as long as the process lives: a logout does not bring the banner back, a relaunch does — and
/// so does either zone changing, which makes another pair.
@MainActor
@Observable
final class BannerDismissals {
    private struct ZonePair: Hashable {
        let device: String
        let server: String

        init(_ mismatch: TimeZoneMismatch) {
            device = mismatch.device.identifier
            server = mismatch.server.identifier
        }
    }

    private var keptZonePairs: Set<ZonePair> = []

    /// "Keep": this device zone beside this server zone is what the user wants.
    func keepTimeZones(of mismatch: TimeZoneMismatch) {
        keptZonePairs.insert(ZonePair(mismatch))
    }

    func keepsTimeZones(of mismatch: TimeZoneMismatch) -> Bool {
        keptZonePairs.contains(ZonePair(mismatch))
    }
}
