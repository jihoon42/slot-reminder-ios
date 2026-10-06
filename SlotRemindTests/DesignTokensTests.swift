import SwiftUI
import Testing
import UIKit

@testable import SlotRemind

/// The colours of docs/design.md §4.1 as tables: the colorsets hold the document's values, the palette maps the hex
/// the server stores to its colorset, and every rendering rule reaches the contrast it promises (§4.1, §5).
@MainActor
@Suite("DesignTokens")
struct DesignTokensTests {
    static let light = UITraitCollection { $0.userInterfaceStyle = .light }
    static let dark = UITraitCollection { $0.userInterfaceStyle = .dark }

    /// The palette's rows of design.md §4.1: light (what the server stores) and dark.
    nonisolated static let paletteTable = [
        ("#FBD5DC", "#6B2A36"), ("#FFDCC2", "#6E3B1C"), ("#FBE7A6", "#6A5519"), ("#E1EFB5", "#4A5A1F"),
        ("#C6EBD2", "#1F5A37"), ("#BFE9E4", "#1C5853"), ("#C9E6F8", "#1F4D6B"), ("#F4D2EE", "#5E2A57"),
    ]

    /// Colours no palette entry has: extremes, saturated primaries and a mid grey.
    nonisolated static let foreignHexes = [
        "#FFFFFF", "#000000", "#FF0000", "#00FF00", "#0000FF", "#FFFF00", "#808080", "#123456",
    ]

    static func resolved(_ color: UIColor, _ traits: UITraitCollection) -> Token.RGB {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return Token.RGB(red: red, green: green, blue: blue)
    }

    static func isClose(_ lhs: Token.RGB, _ rhs: Token.RGB) -> Bool {
        abs(lhs.red - rhs.red) < 0.002 && abs(lhs.green - rhs.green) < 0.002 && abs(lhs.blue - rhs.blue) < 0.002
    }

    // MARK: - The colorsets

    @Test(
        "every named token resolves to the value of design.md §4.1 in light and dark",
        arguments: [
            ("accent", Token.accent, "#5856D6", "#7D7AFF"),
            ("onAccent", Token.onAccent, "#FFFFFF", "#000000"),
            ("blockEvaluation", Token.blockEvaluation, "#5856D6", "#7D7AFF"),
            ("blockSlotWindow", Token.blockSlotWindow, "#5856D6", "#7D7AFF"),
            ("blockEvent", Token.blockEvent, "#8E8E93", "#8E8E93"),
            ("blockClassDefault", Token.blockClassDefault, "#E5E5EA", "#2C2C2E"),
            ("conflictBadge", Token.conflictBadge, "#FF3B30", "#FF453A"),
        ]
    )
    func namedTokens(name: String, token: Color, light: String, dark: String) throws {
        let color = UIColor(token)
        #expect(Self.isClose(Self.resolved(color, Self.light), try #require(Token.RGB(hex: light))), "\(name), light")
        #expect(Self.isClose(Self.resolved(color, Self.dark), try #require(Token.RGB(hex: dark))), "\(name), dark")
    }

    @Test("the palette has the eight colours of §4.1, in order, each with its dark value")
    func palette() throws {
        #expect(Token.palette.map(\.hex) == Self.paletteTable.map(\.0))
        for (entry, row) in zip(Token.palette, Self.paletteTable) {
            let color = UIColor(entry.color)
            #expect(Self.isClose(Self.resolved(color, Self.light), try #require(Token.RGB(hex: row.0))), "\(row.0)")
            #expect(Self.isClose(Self.resolved(color, Self.dark), try #require(Token.RGB(hex: row.1))), "\(row.1)")
        }
    }

    // MARK: - Stored colours

    @Test("a stored palette hex is found whatever its case; anything else is not")
    func paletteLookup() {
        #expect(Token.paletteIndex(hex: "#C9E6F8") == 6)
        #expect(Token.paletteIndex(hex: "#c9e6f8") == 6)
        #expect(Token.paletteIndex(hex: "#FBD5DC") == 0)
        #expect(Token.paletteIndex(hex: "#F4D2EE") == 7)
        #expect(Token.paletteIndex(hex: "#C9E6F9") == nil)
        #expect(Token.paletteIndex(hex: "#1F4D6B") == nil, "the dark value is never stored")
        #expect(Token.paletteIndex(hex: "C9E6F8") == nil)
    }

    @Test(
        "only #RRGGBB parses",
        arguments: [
            ("#000000", Token.RGB(red: 0, green: 0, blue: 0)),
            ("#FFFFFF", Token.RGB(red: 1, green: 1, blue: 1)),
            ("#ff8000", Token.RGB(red: 1, green: 128.0 / 255, blue: 0)),
            ("#12345", nil), ("#1234567", nil), ("123456", nil), ("#12345G", nil), ("#+12345", nil),
            ("#-12345", nil), ("# 12345", nil), ("", nil), ("#", nil), ("#ＦＦＦＦＦＦ", nil),
        ] as [(String, Token.RGB?)]
    )
    func hexParsing(hex: String, expected: Token.RGB?) {
        #expect(Token.RGB(hex: hex) == expected)
    }

    @Test("no colour and an unreadable colour give nil, so the caller uses its default token")
    func missingColour() {
        #expect(Token.classFill(hex: nil) == nil)
        #expect(Token.classFill(hex: "blue") == nil)
        #expect(Token.eventBorder(hex: nil) == nil)
        #expect(Token.eventBorder(hex: "#12") == nil)
        #expect(Token.classColor(hex: nil) == nil)
        #expect(Token.eventBorderColor(hex: "red") == nil)
    }

    // MARK: - Class fills

    @Test("a palette hex fills with its colorset: the stored value in light, the palette's dark value in dark")
    func paletteFill() throws {
        for (light, dark) in Self.paletteTable {
            let fill = try #require(Token.classFill(hex: light.lowercased()))
            let lightValue = Self.resolved(fill, Self.light)
            let darkValue = Self.resolved(fill, Self.dark)
            #expect(Self.isClose(lightValue, try #require(Token.RGB(hex: light))))
            #expect(Self.isClose(darkValue, try #require(Token.RGB(hex: dark))))
            // §4.1: black text on the pastel, white text on the dark value.
            #expect(lightValue.contrast(with: .black) >= 15, "\(light)")
            #expect(darkValue.contrast(with: .white) >= Token.fillTextContrast, "\(dark)")
        }
    }

    @Test(
        "a hex outside the palette fills as it is in light and is darkened in dark until white text has 7:1",
        arguments: foreignHexes
    )
    func foreignFill(hex: String) throws {
        let stored = try #require(Token.RGB(hex: hex))
        let fill = try #require(Token.classFill(hex: hex))
        #expect(Self.isClose(Self.resolved(fill, Self.light), stored))
        let darkValue = Self.resolved(fill, Self.dark)
        #expect(darkValue.contrast(with: .white) >= Token.fillTextContrast - 0.001)
        if stored.contrast(with: .white) >= Token.fillTextContrast {
            #expect(Self.isClose(darkValue, stored), "already dark enough: left alone")
        }
    }

    // MARK: - Event outlines

    @Test("a palette hex outlines an event with the value of the opposite mode, at 3:1 or more on the background")
    func paletteBorder() throws {
        for (light, dark) in Self.paletteTable {
            let border = try #require(Token.eventBorder(hex: light))
            let onLight = Self.resolved(border, Self.light)
            let onDark = Self.resolved(border, Self.dark)
            #expect(Self.isClose(onLight, try #require(Token.RGB(hex: dark))), "light mode draws the dark value")
            #expect(Self.isClose(onDark, try #require(Token.RGB(hex: light))), "dark mode draws the light value")
            #expect(onLight.contrast(with: .white) >= Token.borderContrast, "\(light) on a light background")
            #expect(onDark.contrast(with: .black) >= Token.borderContrast, "\(light) on a dark background")
        }
    }

    @Test("a hex outside the palette outlines an event at 3:1 or more on either background", arguments: foreignHexes)
    func foreignBorder(hex: String) throws {
        let stored = try #require(Token.RGB(hex: hex))
        let border = try #require(Token.eventBorder(hex: hex))
        let onLight = Self.resolved(border, Self.light)
        let onDark = Self.resolved(border, Self.dark)
        #expect(onLight.contrast(with: .white) >= Token.borderContrast - 0.001)
        #expect(onDark.contrast(with: .black) >= Token.borderContrast - 0.001)
        if stored.contrast(with: .white) >= Token.borderContrast {
            #expect(Self.isClose(onLight, stored), "already visible on white: left alone")
        }
        if stored.contrast(with: .black) >= Token.borderContrast {
            #expect(Self.isClose(onDark, stored), "already visible on black: left alone")
        }
    }

    @Test("the default event outline and the other single-value tokens keep the contrast §4.1 states")
    func documentedContrasts() throws {
        let event = UIColor(Token.blockEvent)
        #expect(Self.resolved(event, Self.light).contrast(with: .white) >= Token.borderContrast)
        #expect(Self.resolved(event, Self.dark).contrast(with: .black) >= Token.borderContrast)

        let accent = UIColor(Token.accent)
        let onAccent = UIColor(Token.onAccent)
        for traits in [Self.light, Self.dark] {
            // Small text needs 4.5:1: the accent as text on the background, and the text on an accent fill.
            let background: Token.RGB = traits === Self.dark ? .black : .white
            #expect(Self.resolved(accent, traits).contrast(with: background) >= 4.5)
            #expect(Self.resolved(accent, traits).contrast(with: Self.resolved(onAccent, traits)) >= 4.5)
        }

        let classDefault = UIColor(Token.blockClassDefault)
        #expect(Self.resolved(classDefault, Self.light).contrast(with: .black) >= 4.5)
        #expect(Self.resolved(classDefault, Self.dark).contrast(with: .white) >= 4.5)
    }

    // MARK: - Arithmetic

    @Test("luminance and contrast follow WCAG 2")
    func wcag() throws {
        #expect(Token.RGB.white.relativeLuminance == 1)
        #expect(Token.RGB.black.relativeLuminance == 0)
        #expect(abs(Token.RGB.white.contrast(with: .black) - 21) < 0.000_1)
        let grey = try #require(Token.RGB(hex: "#767676"))
        #expect(abs(grey.contrast(with: .white) - 4.54) < 0.01, "the lightest grey that passes AA on white")
        #expect(abs(Token.RGB.luminance(below: .white, by: 7) - 0.1) < 0.000_1)
        #expect(abs(Token.RGB.luminance(above: .black, by: 3) - 0.1) < 0.000_1)
    }

    @Test("darkening and lightening land on the requested luminance and leave a colour that is already there alone")
    func corrections() throws {
        let yellow = try #require(Token.RGB(hex: "#FFFF00"))
        #expect(abs(yellow.darkened(toLuminance: 0.1).relativeLuminance - 0.1) < 0.000_1)
        #expect(yellow.darkened(toLuminance: 0.95) == yellow)
        let blue = try #require(Token.RGB(hex: "#0000FF"))
        #expect(abs(blue.lightened(toLuminance: 0.1).relativeLuminance - 0.1) < 0.000_1)
        #expect(blue.lightened(toLuminance: 0.05) == blue)
        #expect(abs(Token.RGB.black.lightened(toLuminance: 0.1).relativeLuminance - 0.1) < 0.000_1)
        #expect(Token.RGB.black.darkened(toLuminance: 0.1) == .black)
    }
}
