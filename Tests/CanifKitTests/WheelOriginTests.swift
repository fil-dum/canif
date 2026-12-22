import CoreGraphics
import Testing
@testable import CanifKit

@MainActor
@Suite struct WheelOriginTests {
    private func event(continuous: Bool, vertical: Int32 = 0, horizontal: Int32 = 0,
                       phase: Int64 = 0, momentum: Int64 = 0) throws -> CGEvent {
        let e = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                     wheel1: vertical, wheel2: horizontal, wheel3: 0))
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        return e
    }

    private func isNotch(_ e: CGEvent, logi: Bool) -> Bool { WheelOrigin.isNotch(e, fromLogiOptions: { _ in logi }) }

    @Test func ordinaryWheel() throws {
        #expect(isNotch(try event(continuous: false, vertical: 1), logi: false))
        #expect(isNotch(try event(continuous: false, horizontal: 1), logi: false))
    }

    @Test func logiOptionsWheelMarkedContinuous() throws {
        #expect(isNotch(try event(continuous: true, vertical: 1), logi: true))
        #expect(isNotch(try event(continuous: true, vertical: -2), logi: true))
    }

    @Test func continuousScrollingFromElsewhereGoesThrough() throws {
        #expect(!isNotch(try event(continuous: true, vertical: 1), logi: false))
    }

    @Test func trackpadGoesThrough() throws {
        #expect(!isNotch(try event(continuous: true, vertical: 1, phase: 2), logi: true))
        #expect(!isNotch(try event(continuous: true, vertical: 1, momentum: 2), logi: true))
    }

    @Test func thumbWheelGoesThrough() throws {
        #expect(!isNotch(try event(continuous: true, horizontal: 1), logi: true))
    }
}
