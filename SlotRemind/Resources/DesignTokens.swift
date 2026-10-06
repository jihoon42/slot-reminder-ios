// design-lint: allow — the one file that names colour assets and builds colours from numbers (docs/design.md §8.1).
import SwiftUI
import UIKit

/// The colours of docs/design.md §4.1. Everything a screen draws that is not a system semantic colour comes from
/// here: the colorset names and the reading of `#RRGGBB` never leave this file (§8.1), so a new theme changes the
/// colorsets and the table in the document, not the code.
enum Token {
    // MARK: - Named colours

    /// Buttons, selection, links, the circle behind today's date.
    static let accent = Color("AccentColor")
    /// Text and icons on an accent fill.
    static let onAccent = Color("OnAccent")
    /// The fill of an evaluation block.
    static let blockEvaluation = Color("BlockEvaluation")
    /// A slot window's dashed outline and text; its fill is this colour at 8%.
    static let blockSlotWindow = Color("BlockSlotWindow")
    /// The outline of a personal event that has no colour of its own.
    static let blockEvent = Color("BlockEvent")
    /// The fill of a class (or all-day chip) that has no colour of its own; the text on it is the system primary.
    static let blockClassDefault = Color("BlockClassDefault")
    /// The conflict badge and the current-time line.
    static let conflictBadge = Color("ConflictBadge")

    // MARK: - Class and event colours

    /// One of the eight colours a class or event can have.
    struct PaletteColor: Equatable, Sendable {
        /// What the server stores for it: the light value, `#RRGGBB`.
        let hex: String
        fileprivate let asset: String

        /// The fill: the light value in light mode, the dark value in dark mode.
        var color: Color { Color(asset) }
    }

    /// The palette in the order of design.md §4.1: rose, orange, amber, lime, green, teal, sky, pink.
    static let palette = [
        PaletteColor(hex: "#FBD5DC", asset: "ClassPalette01"),
        PaletteColor(hex: "#FFDCC2", asset: "ClassPalette02"),
        PaletteColor(hex: "#FBE7A6", asset: "ClassPalette03"),
        PaletteColor(hex: "#E1EFB5", asset: "ClassPalette04"),
        PaletteColor(hex: "#C6EBD2", asset: "ClassPalette05"),
        PaletteColor(hex: "#BFE9E4", asset: "ClassPalette06"),
        PaletteColor(hex: "#C9E6F8", asset: "ClassPalette07"),
        PaletteColor(hex: "#F4D2EE", asset: "ClassPalette08"),
    ]

    /// The palette entry stored as `hex`, whatever the case of its digits.
    static func paletteIndex(hex: String) -> Int? {
        let wanted = hex.uppercased()
        return palette.firstIndex { $0.hex == wanted }
    }

    /// The fill of a class block or all-day chip for the colour the server stores (design.md §4.1). A palette value
    /// becomes its colorset, so dark mode gets the palette's dark value. Any other `#RRGGBB` (another client wrote
    /// it) is used as it is in light mode and darkened in dark mode until the white text on it has 7:1, like the
    /// palette's own dark values. nil when there is no colour or it is not `#RRGGBB`: the caller uses its default.
    static func classColor(hex: String?) -> Color? {
        classFill(hex: hex).map { Color(uiColor: $0) }
    }

    /// The outline of a personal event for the colour the server stores (design.md §5). A fill colour is too faint
    /// as a 1.5 pt line, so a palette colour is drawn with the value of the opposite mode — the dark value in light
    /// mode, the light value in dark mode — and any other `#RRGGBB` is moved until it has 3:1 against the
    /// background. nil when there is no colour or it is not `#RRGGBB`: the caller uses `blockEvent`.
    static func eventBorderColor(hex: String?) -> Color? {
        eventBorder(hex: hex).map { Color(uiColor: $0) }
    }

    /// `classColor(hex:)` before it becomes a SwiftUI colour, so tests can resolve it for either mode.
    static func classFill(hex: String?) -> UIColor? {
        guard let hex else { return nil }
        if let index = paletteIndex(hex: hex), let asset = UIColor(named: palette[index].asset) {
            return asset
        }
        guard let rgb = RGB(hex: hex) else { return nil }
        let light = rgb.uiColor
        let dark = rgb.darkened(toLuminance: RGB.luminance(below: RGB.white, by: fillTextContrast)).uiColor
        return UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    /// `eventBorderColor(hex:)` before it becomes a SwiftUI colour.
    static func eventBorder(hex: String?) -> UIColor? {
        guard let hex else { return nil }
        if let index = paletteIndex(hex: hex), let asset = UIColor(named: palette[index].asset) {
            return UIColor { traits in
                let opposite: UIUserInterfaceStyle = traits.userInterfaceStyle == .dark ? .light : .dark
                return asset.resolvedColor(with: traits.modifyingTraits { $0.userInterfaceStyle = opposite })
            }
        }
        guard let rgb = RGB(hex: hex) else { return nil }
        let light = rgb.darkened(toLuminance: RGB.luminance(below: RGB.white, by: borderContrast)).uiColor
        let dark = rgb.lightened(toLuminance: RGB.luminance(above: RGB.black, by: borderContrast)).uiColor
        return UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    /// What the white text on a dark-mode class fill must reach; the palette's dark values are all above it.
    static let fillTextContrast = 7.0
    /// What an outline must reach against the background (WCAG's figure for non-text marks).
    static let borderContrast = 3.0

    // MARK: - Colour arithmetic

    /// An sRGB colour as three components in 0…1, with the WCAG arithmetic the corrections above need.
    struct RGB: Equatable, Sendable {
        let red: Double
        let green: Double
        let blue: Double

        static let white = RGB(red: 1, green: 1, blue: 1)
        static let black = RGB(red: 0, green: 0, blue: 0)

        init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// `#RRGGBB` and nothing else — the spec's `^#[0-9A-Fa-f]{6}$`.
        init?(hex: String) {
            let digits = hex.dropFirst()
            guard
                hex.hasPrefix("#"), digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }),
                let value = UInt32(digits, radix: 16)
            else {
                return nil
            }
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
        }

        /// WCAG 2 relative luminance: 0 for black, 1 for white.
        var relativeLuminance: Double {
            0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
        }

        /// WCAG 2 contrast ratio, 1…21.
        func contrast(with other: RGB) -> Double {
            let lighter = max(relativeLuminance, other.relativeLuminance)
            let darker = min(relativeLuminance, other.relativeLuminance)
            return (lighter + 0.05) / (darker + 0.05)
        }

        /// The luminance a colour may have at most to stand `ratio`:1 below `lighter`.
        static func luminance(below lighter: RGB, by ratio: Double) -> Double {
            (lighter.relativeLuminance + 0.05) / ratio - 0.05
        }

        /// The luminance a colour must have at least to stand `ratio`:1 above `darker`.
        static func luminance(above darker: RGB, by ratio: Double) -> Double {
            ratio * (darker.relativeLuminance + 0.05) - 0.05
        }

        /// The same hue scaled towards black in linear light until its luminance is `ceiling`; unchanged when it
        /// already is that dark.
        func darkened(toLuminance ceiling: Double) -> RGB {
            let luminance = relativeLuminance
            guard luminance > ceiling, luminance > 0 else { return self }
            let scale = max(ceiling, 0) / luminance
            return RGB(
                red: Self.encoded(Self.linear(red) * scale),
                green: Self.encoded(Self.linear(green) * scale),
                blue: Self.encoded(Self.linear(blue) * scale)
            )
        }

        /// The same hue mixed towards white in linear light until its luminance is `floor`; unchanged when it
        /// already is that light.
        func lightened(toLuminance floor: Double) -> RGB {
            let luminance = relativeLuminance
            guard luminance < floor, luminance < 1 else { return self }
            let mix = (min(floor, 1) - luminance) / (1 - luminance)
            func lift(_ component: Double) -> Double {
                let value = Self.linear(component)
                return Self.encoded(value + mix * (1 - value))
            }
            return RGB(red: lift(red), green: lift(green), blue: lift(blue))
        }

        var uiColor: UIColor {
            UIColor(red: red, green: green, blue: blue, alpha: 1)
        }

        /// sRGB component → linear light.
        private static func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }

        /// Linear light → sRGB component.
        private static func encoded(_ value: Double) -> Double {
            let clamped = min(max(value, 0), 1)
            return clamped <= 0.003_130_8 ? clamped * 12.92 : 1.055 * pow(clamped, 1 / 2.4) - 0.055
        }
    }
}
