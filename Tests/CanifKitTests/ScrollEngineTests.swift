import CoreGraphics
import Foundation
import Testing
@testable import CanifKit

/// Séquences mesurées sur la référence à 120 Hz (outil `.reference/outils/mesure-defilement`): un cran
/// isolé, pixels envoyés image par image.
private enum Measured {
    static let base = [1, 2, 3, 4, 4, 4, 4, 4, 4, 4, 3, 3, 3, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1]
    static let step60 = [3, 5, 6, 7, 8, 8, 8, 8, 7, 7, 6, 6, 6, 5, 5, 4, 4, 4, 3, 3, 3, 3, 2, 2, 2, 2,
                         1, 1, 1, 1, 1, 1, 1, 1]
    static let duration1 = [11, 14, 13, 11, 8, 7, 5, 4, 3, 2, 1, 1, 1]
    static let duration2 = [7, 11, 11, 10, 9, 8, 6, 5, 4, 3, 2, 2, 1, 1, 1]
    static let duration3 = [5, 7, 8, 8, 8, 7, 7, 6, 5, 4, 3, 3, 2, 2, 1, 1, 1]
    static let duration5 = Array(repeating: 1, count: 29)
    static let dash = [8, 14, 18, 21, 22, 23, 23, 22, 21, 20, 19, 18, 17, 16, 14, 13, 12, 11, 10, 10, 9, 8, 7, 7,
                       6, 6, 5, 5, 4, 4, 3, 3, 3, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1]
}

/// Les pixels non nuls envoyés pour une distance, image par image.
private func run(_ distance: Double, duration: Double, deadZone: Double = 1, frames: Int = 600) -> [Int] {
    var a = ScrollAnimator(duration: duration)
    a.deadZone = deadZone
    a.add(distance)
    return (0..<frames).map { _ in a.step() }.filter { $0 != 0 }
}

private func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-9 } ?? false }

private func deltas(_ lines: Int, horizontal: Int = 0) -> WheelDeltas {
    WheelDeltas(lines: (lines, horizontal), fixed: (Double(lines), Double(horizontal)), points: (lines * 10, horizontal * 10))
}

struct ScrollAnimatorTests {
    @Test func singleNotchMatchesReference() {
        #expect(run(33.6 * 2.7, duration: 4.35) == Measured.base)
        #expect(run(60 * 2.7, duration: 4.35) == Measured.step60)
    }

    @Test func durationShapesTheCurve() {
        #expect(run(90.72, duration: 1) == Measured.duration1)
        #expect(run(90.72, duration: 2) == Measured.duration2)
        #expect(run(90.72, duration: 3) == Measured.duration3)
        #expect(run(90.72, duration: 5) == Measured.duration5)
    }

    @Test func dashMultipliesTheDistance() {
        let d = 33.6 * 2.7 * ScrollRules.dashFactor
        #expect(run(d, duration: 4.35) == Measured.dash)
    }

    @Test func deadZoneDropsSmallFrames() {
        // Zone morte de 5: un cran seul n'envoie rien (mesuré).
        #expect(run(90.72, duration: 4.35, deadZone: 5).isEmpty)
        #expect(run(-90.72, duration: 4.35) == Measured.base.map { -$0 })
    }

    @Test func reverseNotchMatchesReference() {
        // Trois crans vers le bas puis trois vers le haut, toutes les 80 ms (images 0, 10, 19, 29, 38, 48).
        let notches: [Int: Double] = [0: 90.72, 10: 90.72, 19: 90.72, 29: -90.72, 38: -90.72, 48: -90.72]
        var a = ScrollAnimator(duration: 4.35)
        var out: [Int] = []
        for frame in 0..<45 {
            if let d = notches[frame] { a.add(d) }
            out.append(a.step())
        }
        // Mesuré sur la référence (aller-retour, réglages par défaut).
        #expect(Array(out[27...]) == [7, 7, 3, 1, 0, -1, -2, -3, -3, -3, -3, -5, -6, -7, -7, -7, -7, -7])
    }

    @Test func followIsMonotonic() {
        var last = 1.0
        for d in stride(from: 1.0, through: 5.0, by: 0.05) {
            let f = ScrollAnimator.follow(forDuration: d)
            #expect(f < last && f > 0)
            last = f
        }
    }
}

struct ScrollRulesTests {
    @Test func reversesEachAxis() {
        var s = ScrollSettings()
        let r = ScrollRules.decide(deltas(-1, horizontal: 1), settings: s, hotkeys: ScrollHotkeys())
        #expect(r.passed == nil)
        #expect(near(r.smoothed?.vertical, 90.72))
        #expect(near(r.smoothed?.horizontal, -90.72))
        s.reverseHorizontal = false
        let r2 = ScrollRules.decide(deltas(-1, horizontal: 1), settings: s, hotkeys: ScrollHotkeys())
        #expect(near(r2.smoothed?.horizontal, 90.72))
    }

    @Test func smoothingOffPassesTheReversedNotch() {
        var s = ScrollSettings()
        s.smooth = false
        let r = ScrollRules.decide(deltas(-3), settings: s, hotkeys: ScrollHotkeys())
        #expect(r.smoothed == nil)
        #expect(r.passed == deltas(3))
    }

    @Test func oneAxisOffKeepsItInTheOriginalEvent() {
        var s = ScrollSettings()
        s.smoothVertical = false
        let r = ScrollRules.decide(deltas(-1, horizontal: -1), settings: s, hotkeys: ScrollHotkeys())
        #expect(r.passed == deltas(1))
        #expect(r.smoothed?.vertical == 0)
        #expect(near(r.smoothed?.horizontal, 90.72))
    }

    @Test func toggledRawNotchLetsQuartzRecomputePoints() {
        var s = ScrollSettings()
        s.smooth = false
        var keys = ScrollHotkeys()
        keys.flagsChanged(key: KeyCodes.shiftLeft, flags: .maskShift)
        let r = ScrollRules.decide(deltas(-1), settings: s, hotkeys: keys)
        #expect(r.passed?.pointsFromLines == true)
        #expect(ScrollRules.decide(deltas(-1), settings: s, hotkeys: ScrollHotkeys()).passed?.pointsFromLines == false)
    }

    @Test func blockToggleAndDash() {
        let s = ScrollSettings()
        var keys = ScrollHotkeys()
        keys.flagsChanged(key: KeyCodes.commandLeft, flags: .maskCommand)
        let blocked = ScrollRules.decide(deltas(-1), settings: s, hotkeys: keys)
        #expect(blocked.smoothed == nil && blocked.passed == deltas(1))
        keys.flagsChanged(key: KeyCodes.commandLeft, flags: [])
        keys.flagsChanged(key: KeyCodes.shiftLeft, flags: .maskShift)
        let toggled = ScrollRules.decide(deltas(-1), settings: s, hotkeys: keys)
        #expect(toggled.smoothed?.vertical == 0 && near(toggled.smoothed?.horizontal, 90.72))
        keys.flagsChanged(key: KeyCodes.shiftLeft, flags: [])
        keys.flagsChanged(key: KeyCodes.optionLeft, flags: .maskAlternate)
        let dashed = ScrollRules.decide(deltas(-1), settings: s, hotkeys: keys)
        #expect(abs((dashed.smoothed?.vertical ?? 0) - 453.6) < 1e-9)
    }

    @Test func roleFromAButtonActsLikeTheKey() {
        var s = ScrollSettings()
        s.block = nil
        var keys = ScrollHotkeys()
        keys.role(.block, down: true)
        #expect(ScrollRules.decide(deltas(-1), settings: s, hotkeys: keys).smoothed == nil)
        keys.role(.block, down: false)
        #expect(ScrollRules.decide(deltas(-1), settings: s, hotkeys: keys).smoothed != nil)
    }

    @Test func stepIsAMinimumAgainstTheNotchSize() {
        var s = ScrollSettings()
        s.step = 1
        s.speed = 1
        #expect(ScrollRules.decide(deltas(-1), settings: s, hotkeys: ScrollHotkeys()).smoothed?.vertical == 10)
        #expect(ScrollRules.decide(deltas(-3), settings: s, hotkeys: ScrollHotkeys()).smoothed?.vertical == 30)
        s.step = 20
        #expect(ScrollRules.decide(deltas(-1), settings: s, hotkeys: ScrollHotkeys()).smoothed?.vertical == 20)
    }
}

struct ScrollMotionTests {
    private func frames(_ m: inout ScrollMotion, from t0: Double, count: Int) -> [(Double, ScrollEmission)] {
        (1...count).flatMap { i -> [(Double, ScrollEmission)] in
            let t = t0 + Double(i) / 120
            return m.frame(at: t).map { (t, $0) }
        }
    }

    @Test func plainModeMarksStartAndEndOfContact() {
        var m = ScrollMotion(duration: 4.35)
        let start = m.notch(vertical: 90.72, horizontal: 0, duration: 4.35, deadZone: 1, at: 0)
        #expect(start == [ScrollEmission()])
        let out = frames(&m, from: 0, count: 200)
        let marks = out.filter { !$0.1.isMove }.map(\.0)
        #expect(marks.count == 1)
        #expect(abs(marks[0] - 0.183) < 0.01)
        #expect(out.map(\.1.vertical).reduce(0, +) == Measured.base.reduce(0, +))
        #expect(m.isFinished)
    }

    @Test func trackpadModeCarriesPhases() {
        var m = ScrollMotion(duration: 4.35)
        m.simulatesTrackpad = true
        let start = m.notch(vertical: 90.72, horizontal: 0, duration: 4.35, deadZone: 1, at: 0)
        #expect(start == [ScrollEmission(phase: 1, gestures: [.mayBegin, .begin, .began])])
        let out = frames(&m, from: 0, count: 200).map(\.1)
        #expect(out.first?.phase == 2 && out.first?.gestures == [.changed])
        let end = out.firstIndex { $0.phase == 4 }!
        #expect(out[end].gestures == [.ended, .end])
        #expect(out[end + 1].momentum == 1)
        #expect(out.last?.momentum == 3 && out.last?.isMove == false)
        #expect(m.isFinished)
    }

    @Test func notchDuringMomentumRestartsContact() {
        var m = ScrollMotion(duration: 4.35)
        _ = m.notch(vertical: 90.72, horizontal: 0, duration: 4.35, deadZone: 1, at: 0)
        _ = frames(&m, from: 0, count: 24)
        let again = m.notch(vertical: 90.72, horizontal: 0, duration: 4.35, deadZone: 1, at: 0.2)
        #expect(again == [ScrollEmission(), ScrollEmission()])
    }
}

struct ScrollHotkeysTests {
    @Test func modifiersFollowTheirFlags() {
        var k = ScrollHotkeys()
        let s = ScrollSettings()
        k.flagsChanged(key: KeyCodes.optionLeft, flags: .maskAlternate)
        #expect(k.isActive(.dash, in: s))
        k.flagsChanged(key: KeyCodes.optionLeft, flags: [])
        #expect(!k.isActive(.dash, in: s))
    }

    @Test func mouseButtonHotkey() {
        var s = ScrollSettings()
        s.dash = ScrollHotkey(.mouse, 3)
        var k = ScrollHotkeys()
        k.button(3, down: true)
        #expect(k.isActive(.dash, in: s))
        k.button(3, down: false)
        #expect(!k.isActive(.dash, in: s))
    }
}
