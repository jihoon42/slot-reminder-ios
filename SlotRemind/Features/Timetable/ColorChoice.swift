import Foundation

/// The colour row's choice in the class and event editors (docs/app-ios.md §4, design.md §4.1): no colour — the
/// kind's default look — one of the palette's eight, or a `#RRGGBB` from elsewhere.
enum ColorChoice: Equatable, Sendable {
    /// No colour: the default fill of a class, the default outline of an event.
    case standard
    /// `Token.palette[index]`.
    case palette(Int)
    /// A `#RRGGBB` that is not in the palette — another client stored it. Sent back as it came unless the user
    /// picks something else.
    case other(String)

    init(hex: String?) {
        guard let hex else {
            self = .standard
            return
        }
        self = Token.paletteIndex(hex: hex).map(ColorChoice.palette) ?? .other(hex)
    }

    /// What the server stores: the palette's light value (docs/design.md §4.1).
    var hex: String? {
        switch self {
        case .standard: nil
        case .palette(let index): Token.palette.indices.contains(index) ? Token.palette[index].hex : nil
        case .other(let hex): hex
        }
    }
}
