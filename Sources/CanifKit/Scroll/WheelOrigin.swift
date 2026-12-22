import AppKit

/// Tells a wheel notch from continuous scrolling.
///
/// Logi Options+ takes over the wheel of the mice it manages and posts the notches itself, one event
/// per notch, but marked continuous like a trackpad's (measured with an MX Master 3S).
@MainActor
final class WheelOrigin {
    private static let logiOptions = "com.logi.cp-dev-mgr"
    /// The last process looked up: a wheel sends its events in bursts from the same one.
    private var last: (pid: pid_t, isLogi: Bool)?

    func isNotch(_ event: CGEvent) -> Bool {
        Self.isNotch(event, fromLogiOptions: { self.isLogiOptions($0) })
    }

    static func isNotch(_ event: CGEvent, fromLogiOptions: (pid_t) -> Bool) -> Bool {
        guard event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 else { return true }
        // A trackpad or a Magic Mouse always gives a phase. The thumb wheel (horizontal) sends many
        // small movements instead of notches: it goes through as is.
        return event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0
            && event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
            && event.getIntegerValueField(.scrollWheelEventDeltaAxis1) != 0
            && event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == 0
            && fromLogiOptions(pid_t(truncatingIfNeeded: event.getIntegerValueField(.eventSourceUnixProcessID)))
    }

    private func isLogiOptions(_ pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        if let last, last.pid == pid { return last.isLogi }
        let isLogi = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == Self.logiOptions
        last = (pid, isLogi)
        return isLogi
    }
}
