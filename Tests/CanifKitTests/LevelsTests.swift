import SwiftUI
import Testing
@testable import CanifKit

@MainActor
@Suite struct LevelsTests {
    @Test func stepsAreSixteenths() {
        #expect(LevelStep.next(0.5, up: true, fine: false) == 0.5625)
        #expect(LevelStep.next(0.5, up: false, fine: false) == 0.4375)
        #expect(LevelStep.next(0.5, up: true, fine: true) == 0.515625)
    }

    @Test func stepsJoinTheGridAndStayInRange() {
        #expect(LevelStep.next(0.06, up: true, fine: false) == 0.0625)
        #expect(LevelStep.next(0.07, up: false, fine: false) == 0.0625)
        #expect(LevelStep.next(1, up: true, fine: false) == 1)
        #expect(LevelStep.next(0, up: false, fine: false) == 0)
    }

    @Test func onlyAFullOrEmptyLevelIsPastItsEnd() {
        #expect(LevelStep.isPastEnd(1, up: true) && LevelStep.isPastEnd(0, up: false))
        #expect(!LevelStep.isPastEnd(1, up: false) && !LevelStep.isPastEnd(0, up: true))
        // Le pas qui atteint le bout n'étire pas encore.
        #expect(!LevelStep.isPastEnd(15 / 16, up: true) && !LevelStep.isPastEnd(1 / 64, up: false))
    }

    @Test func sixteenPressesGoFromSilenceToFull() {
        var value: Float = 0
        for _ in 0..<16 { value = LevelStep.next(value, up: true, fine: false) }
        #expect(value == 1)
        for _ in 0..<16 { value = LevelStep.next(value, up: false, fine: false) }
        #expect(value == 0)
    }

    @Test func speakerFollowsTheLevelUnlessHeadphones() {
        // Une onde de plus par quart.
        #expect(LevelDisplay.volumeSymbol(0.5, muted: false, device: nil) == "speaker.wave.1.fill")
        #expect(LevelDisplay.volumeSymbol(0.5, muted: true, device: nil) == "speaker.slash.fill")
        #expect(LevelDisplay.volumeSymbol(0, muted: false, device: nil) == "speaker.slash.fill")
        #expect(LevelDisplay.volumeSymbol(0.0625, muted: false, device: nil) == "speaker.fill")
        #expect(LevelDisplay.volumeSymbol(0.25, muted: false, device: nil) == "speaker.fill")
        #expect(LevelDisplay.volumeSymbol(0.3125, muted: false, device: nil) == "speaker.wave.1.fill")
        #expect(LevelDisplay.volumeSymbol(0.5625, muted: false, device: nil) == "speaker.wave.2.fill")
        #expect(LevelDisplay.volumeSymbol(0.75, muted: false, device: nil) == "speaker.wave.2.fill")
        #expect(LevelDisplay.volumeSymbol(0.8125, muted: false, device: nil) == "speaker.wave.3.fill")
        #expect(LevelDisplay.volumeSymbol(1, muted: false, device: nil) == "speaker.wave.3.fill")
        #expect(LevelDisplay.volumeSymbol(0.5, muted: false, device: "airpods.pro") == "airpods.pro")
    }

    /// Le corps reste au même pixel, barré ou non, avec ou sans ondes.
    @MainActor @Test func speakerBodyStaysInPlace() throws {
        func body(_ symbol: String) throws -> [Int] {
            let renderer = ImageRenderer(content: SpeakerSymbol(symbol).frame(width: 40, height: 30).background(.black))
            renderer.scale = 4
            let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            func isWhite(_ x: Int, _ y: Int) -> Bool { (bitmap.colorAt(x: x, y: y)?.redComponent ?? 0) > 0.9 }
            // Le haut du corps et ses deux côtés, à gauche des ondes (la troisième monte plus haut que lui).
            let middle = bitmap.pixelsHigh / 2
            let left = (0..<bitmap.pixelsWide).first { x in (middle - 20..<middle + 20).contains { isWhite(x, $0) } }
            let top = (0..<middle).first { y in (0..<72).contains { isWhite($0, y) } }
            let row = try #require(top) + 8
            var right = try #require((0..<bitmap.pixelsWide).first { isWhite($0, row) })
            while isWhite(right + 1, row) { right += 1 }
            return [try #require(left), row, right]
        }
        let still = try body("speaker.fill")
        for symbol in ["speaker.slash.fill", "speaker.wave.1.fill", "speaker.wave.3.fill"] { #expect(try body(symbol) == still, "\(symbol)") }
    }

    @Test func headphonesAreKnownByModelThenByName() {
        #expect(AppleHeadphones.productID(modelUID: "2014 4c") == 0x2014)
        #expect(AppleHeadphones.productID(modelUID: "2014 5e") == nil)
        #expect(AppleHeadphones.symbol(productID: 0x2014, name: "Écouteurs") == "airpods.pro")
        #expect(AppleHeadphones.symbol(productID: nil, name: "AirPods Max de Marie") == "airpods.max")
        #expect(AppleHeadphones.symbol(productID: nil, name: "Enceinte") == nil)
    }
}
