import Foundation
import Testing
@testable import CanifKit

private final class FakeBlocker: SleepBlocker {
    var held = false
    var refuse = false
    var blocks = 0
    func block() -> Bool {
        guard !refuse else { return false }
        blocks += 1
        held = true
        return true
    }
    func release() { held = false }
}

@MainActor
private final class FakeClock {
    var now = Date(timeIntervalSince1970: 1_000_000)
    func advance(minutes: Double) { now = now.addingTimeInterval(minutes * 60) }
}

@MainActor
struct KeepAwakeTests {
    private func make() -> (KeepAwake, FakeBlocker, FakeClock) {
        let blocker = FakeBlocker(), clock = FakeClock()
        return (KeepAwake(blocker: blocker, clock: { clock.now }), blocker, clock)
    }

    @Test func inactiveAtLaunch() {
        let (awake, blocker, _) = make()
        #expect(!awake.isActive)
        #expect(!blocker.held)
        #expect(awake.remainingMinutes == nil)
    }

    @Test func unlimitedHoldsUntilStopped() {
        let (awake, blocker, clock) = make()
        awake.activate(.unlimited)
        clock.advance(minutes: 60 * 24)
        awake.tick()
        #expect(awake.isActive)
        #expect(blocker.held)
        #expect(awake.remainingMinutes == nil)
        awake.deactivate()
        #expect(!awake.isActive)
        #expect(!blocker.held)
    }

    @Test(arguments: [AwakeDuration.minutes30, .hour1, .hours2])
    func timedDurationEndsThenSleepIsNormal(_ duration: AwakeDuration) {
        let (awake, blocker, clock) = make()
        var changes: [Bool] = []
        awake.onChange = { changes.append($0) }
        awake.activate(duration)
        #expect(awake.remainingMinutes == duration.rawValue)
        clock.advance(minutes: Double(duration.rawValue) - 0.5)
        awake.tick()
        #expect(awake.isActive)
        #expect(awake.remainingMinutes == 1)
        clock.advance(minutes: 0.5)
        awake.tick()
        #expect(!awake.isActive)
        #expect(!blocker.held)
        #expect(changes == [true, false])
    }

    @Test func toggleStartsUnlimitedThenStops() {
        let (awake, blocker, _) = make()
        awake.toggle()
        #expect(awake.isActive)
        #expect(awake.duration == .unlimited)
        awake.toggle()
        #expect(!awake.isActive)
        #expect(!blocker.held)
    }

    @Test func newDurationReplacesOldOne() {
        let (awake, blocker, clock) = make()
        awake.activate(.minutes30)
        clock.advance(minutes: 20)
        awake.activate(.hour1)
        #expect(awake.remainingMinutes == 60)
        clock.advance(minutes: 30)
        awake.tick()
        #expect(awake.isActive)
        #expect(blocker.held)
    }

    @Test func refusedAssertionStaysInactive() {
        let (awake, blocker, _) = make()
        blocker.refuse = true
        #expect(!awake.activate(.hour1))
        #expect(!awake.isActive)
    }

    @Test func deactivateWhenInactiveDoesNothing() {
        let (awake, _, _) = make()
        var calls = 0
        awake.onChange = { _ in calls += 1 }
        awake.deactivate()
        #expect(calls == 0)
    }

    @Test func formatting() {
        #expect(KeepAwake.format(42) == "42 min")
        #expect(KeepAwake.format(120) == tr("2 h", "2 hr"))
        #expect(KeepAwake.format(90) == tr("1 h 30", "1 hr 30 min"))
        #expect(KeepAwake.format(65) == tr("1 h 05", "1 hr 5 min"))
    }

    /// La vraie assertion IOKit: prise puis rendue sans erreur.
    @Test func realAssertionBlocksAndReleases() {
        let assertion = DisplaySleepAssertion()
        #expect(assertion.block())
        #expect(assertion.block())
        assertion.release()
        assertion.release()
    }
}
