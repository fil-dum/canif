import IslandKit
import Testing
@testable import CanifKit

@MainActor
@Suite struct LockScreenTests {
    /// Des minuteries qu'on déclenche à la main, dans l'ordre de leur délai.
    final class Clock {
        final class Timer: IslandTimer {
            let delay: Double
            let action: @MainActor () -> Void
            var cancelled = false
            init(_ delay: Double, _ action: @escaping @MainActor () -> Void) { self.delay = delay; self.action = action }
            func cancel() { cancelled = true }
        }
        var timers: [Timer] = []
        var schedule: IslandModel.Scheduler {
            { [unowned self] delay, action in
                let timer = Timer(delay, action)
                timers.append(timer)
                return timer
            }
        }
        /// Déclenche ce qui tombe d'ici `seconds`.
        @MainActor func run(_ seconds: Double) {
            for timer in timers.sorted(by: { $0.delay < $1.delay }) where !timer.cancelled && timer.delay <= seconds {
                timer.cancelled = true
                timer.action()
            }
        }
    }

    final class Calls { var raised: [Bool] = [] }

    let island = IslandModel()
    let clock = Clock()
    let calls = Calls()

    var raised: [Bool] { calls.raised }

    func presenter() -> LockScreenPresenter {
        LockScreenPresenter(island: island, raise: { [calls] in calls.raised.append($0) }, schedule: clock.schedule)
    }

    @Test func lockingShowsThePadlockAboveTheLockScreen() {
        let lock = presenter()
        lock.locked()
        #expect(raised == [true])
        #expect(island.wings(.notch) != nil)
    }

    @Test func unlockingOpensThenLeavesThenLowers() {
        let lock = presenter()
        lock.locked()
        lock.unlocked()
        #expect(island.wings(.notch) != nil)
        clock.run(LockScreenPresenter.openHold)
        #expect(island.wings(.notch) == nil)
        #expect(raised == [true])
        clock.run(10)
        #expect(raised == [true, false])
    }

    @Test func lockingAgainBeforeTheEndKeepsThePadlock() {
        let lock = presenter()
        lock.locked()
        lock.unlocked()
        lock.locked()
        clock.run(10)
        #expect(island.wings(.notch) != nil)
        #expect(raised == [true])
    }

    @Test func turnedOffShowsNothing() {
        let lock = presenter()
        lock.isEnabled = false
        lock.locked()
        lock.unlocked()
        #expect(raised.isEmpty)
        #expect(island.wings(.notch) == nil)
    }

    @Test func turningOffWhileLockedClearsTheIsland() {
        let lock = presenter()
        lock.locked()
        lock.isEnabled = false
        #expect(raised == [true, false])
        #expect(island.wings(.notch) == nil)
    }
}
