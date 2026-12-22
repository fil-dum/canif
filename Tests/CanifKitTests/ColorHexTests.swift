import AppKit
import Testing
@testable import CanifKit

struct ColorHexTests {
    @Test func knownSRGBColors() {
        let cases: [(Double, Double, Double, String)] = [
            (0, 0, 0, "#000000"),
            (1, 1, 1, "#FFFFFF"),
            (1, 0, 0, "#FF0000"),
            (26 / 255, 43 / 255, 60 / 255, "#1A2B3C"),
            (232 / 255, 85 / 255, 61 / 255, "#E8553D"),
        ]
        for (r, g, b, hex) in cases {
            let color = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
            #expect(ColorHex.string(from: color) == hex)
        }
    }

    @Test func uppercaseAndRounding() {
        #expect(ColorHex.string(red: 0.5, green: 0.5, blue: 0.5) == "#808080")
        #expect(ColorHex.string(red: 171 / 255, green: 205 / 255, blue: 239 / 255) == "#ABCDEF")
    }

    @Test func otherColorSpacesConvertToSRGB() throws {
        // Une couleur sRGB passée en Display P3 doit revenir au même code.
        let srgb = NSColor(srgbRed: 26 / 255, green: 43 / 255, blue: 60 / 255, alpha: 1)
        let p3 = try #require(srgb.usingColorSpace(.displayP3))
        #expect(p3.redComponent != srgb.redComponent)
        #expect(ColorHex.string(from: p3) == "#1A2B3C")
        // Le rouge pur de Display P3 sort du gamut sRGB: il est ramené au rouge sRGB.
        #expect(ColorHex.string(from: NSColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1)) == "#FF0000")
    }

    @Test func outOfRangeComponentsAreClamped() {
        #expect(ColorHex.string(red: 1.2, green: -0.1, blue: 0.5) == "#FF0080")
    }

    @Test func parsesCodes() throws {
        let c = try #require(ColorHex.components("#1A2B3C"))
        #expect(ColorHex.string(red: c.red, green: c.green, blue: c.blue) == "#1A2B3C")
        #expect(ColorHex.components("abcdef") != nil)
        #expect(ColorHex.components("#12345") == nil)
        #expect(ColorHex.components("#GGGGGG") == nil)
    }
}

struct PipetteCopyTests {
    private func freshPasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("canif.tests.\(UUID())"))
    }

    @Test func clickCopiesTheCode() {
        let pasteboard = freshPasteboard()
        defer { pasteboard.releaseGlobally() }
        let hex = PipetteCopy.handle(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), pasteboard: pasteboard)
        #expect(hex == "#FF0000")
        #expect(pasteboard.string(forType: .string) == "#FF0000")
    }

    @Test func escapeCopiesNothing() {
        let pasteboard = freshPasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("avant", forType: .string)
        #expect(PipetteCopy.handle(nil, pasteboard: pasteboard) == nil)
        #expect(pasteboard.string(forType: .string) == "avant")
    }
}
