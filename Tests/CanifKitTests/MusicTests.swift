import Foundation
import Testing
@testable import CanifKit

@MainActor
@Suite struct MusicTests {
    private func track(_ json: String) throws -> Track { try JSONDecoder().decode(Track.self, from: Data(json.utf8)) }

    @Test func theRelayLineIsRead() throws {
        let track = try track(#"{"app":"com.apple.Music","title":"T","artist":"A","playing":true,"duration":200,"elapsed":10,"timestamp":1000,"rate":1,"shuffle":3,"repeat":2,"canSeek":true}"#)
        #expect(track.isShuffled == true)
        #expect(track.repeatMode == .one)
        #expect(track.isLiked == nil)
        #expect(track.position(at: Date(timeIntervalSince1970: 1005)) == 15)
        #expect(track.position(at: Date(timeIntervalSince1970: 9000)) == 200)
    }

    @Test func aPausedTrackStaysStill() throws {
        let track = try track(#"{"title":"T","playing":false,"duration":200,"elapsed":10,"timestamp":1000,"rate":0}"#)
        #expect(track.position(at: Date(timeIntervalSince1970: 1005)) == 10)
        #expect(track.isShuffled == nil)
    }

    @Test func titlesLoseTheirExtras() {
        #expect(Track.shortened("Turn On The Lights again.. (feat. Future)") == "Turn On The Lights again..")
        #expect(Track.shortened("Chanson [Remix] (Live)") == "Chanson")
        #expect(Track.shortened("Chanson feat. Untel") == "Chanson")
        #expect(Track.shortened("(Sans titre)") == "(Sans titre)")
        #expect(Track.shortened("Défaite") == "Défaite")
    }

    @Test func timesAreWrittenLikeAPlayer() {
        #expect(Track.time(75) == "1:15")
        #expect(Track.time(3725) == "1:02:05")
        #expect(Track.time(.nan) == "0:00")
    }

    @Test func linksNeedAStore() throws {
        #expect(try track(#"{"title":"T","storeID":42}"#).link?.absoluteString == "https://music.apple.com/song/42")
        #expect(try track(#"{"title":"T","id":"spotify:track:abc"}"#).link?.absoluteString == "https://open.spotify.com/track/abc")
        #expect(try track(#"{"title":"T","id":"8950::8952"}"#).link == nil)
    }

    @Test func theVividColorWinsOverTheBackground() {
        typealias RGB = ArtworkPalette.RGB
        let orange = RGB(r: 0.9, g: 0.35, b: 0.2), black = RGB(r: 0.05, g: 0.05, b: 0.05)
        let palette = ArtworkPalette(pixels: Array(repeating: black, count: 700) + Array(repeating: orange, count: 300))
        #expect(abs(palette.main.r - 0.9) < 0.01 && abs(palette.main.g - 0.35) < 0.01)
        #expect(ArtworkPalette(pixels: Array(repeating: black, count: 100)).main.brightness >= 0.499)
    }

    /// Une pochette presque toute noire donne sa couleur vive, pas un gris.
    @Test func aDarkCoverKeepsItsColor() {
        typealias RGB = ArtworkPalette.RGB
        let dark = RGB(r: 0.12, g: 0.04, b: 0.04), yellow = RGB(r: 0.78, g: 0.76, b: 0.25)
        let palette = ArtworkPalette(pixels: Array(repeating: dark, count: 950) + Array(repeating: yellow, count: 50))
        #expect(palette.main.g > 0.7)
    }

    /// Music n'annonce pas toujours l'ordre de lecture: le bouton reste là et se lit dans Music.
    @Test func musicAlwaysHasItsFirstButton() {
        let state = MusicState(sendsCommands: false)
        state.update(Track(app: MusicFavorite.app, title: "T"))
        #expect(state.firstButtonLook?.isEnabled == true)
        state.firstButton = .repeat
        #expect(state.firstButtonLook?.symbol == "repeat")
        #expect(state.firstButtonLook?.isEnabled == true)
    }

    @Test func theFirstButtonFollowsTheApp() {
        let state = MusicState(sendsCommands: false)
        state.update(Track(title: "T", isShuffled: nil, repeatMode: .one))
        #expect(state.firstButtonLook?.isEnabled == false)
        state.firstButton = .repeat
        #expect(state.firstButtonLook?.symbol == "repeat.1")
        #expect(state.firstButtonLook?.isActive == true)
        state.firstButton = .copy
        #expect(state.firstButtonLook?.isEnabled == false)
    }

    @Test func lowSoundsRaiseTheFirstBars() {
        var analyzer = LevelAnalyzer()
        func tone(_ frequency: Float) -> [Float] { (0..<LevelAnalyzer.size).map { 0.3 * sin(2 * .pi * frequency * Float($0) / 48000) } }
        let low = analyzer.levels(tone(90))
        #expect(low[0] > 0.9 && low[4] < 0.3)
        analyzer = LevelAnalyzer()
        let high = analyzer.levels(tone(2000))
        #expect(high[4] > 0.9 && high[0] < 0.3)
    }
}
