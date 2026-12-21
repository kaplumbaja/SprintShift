import Foundation

/// How often to look at Chrome. Quick while a ride runs or could start by pedalling (SprintShift
/// starts one after 3 s of pedalling, whichever app is in front); slow while a ride can only start
/// from a click in Chrome, because leaving Chrome is noticed by itself and looks again at once.
public enum PollPace {
    public static let riding: TimeInterval = 0.25
    public static let pedalling: TimeInterval = 0.5
    public static let ready: TimeInterval = 2
    public static let idle: TimeInterval = 5
    /// Chrome's launch is noticed by itself; this only covers a launch that was missed.
    public static let chromeClosed: TimeInterval = 30

    /// `rideSeen`: a ride was running at the last good reading.
    public static func interval(for status: BridgeStatus, rideSeen: Bool = false) -> TimeInterval {
        switch status {
        case .connected(let s):
            if s.hasRide { return riding }
            if s.phase == .finished || !s.devices.trainer { return idle }   // pedalling starts nothing
            return s.cadence > 0 ? pedalling : ready
        case .chromeNotRunning: return chromeClosed
        case .noTab: return idle
        // Mid-ride (a reload, a hiccup): find the ride again soon
        case .javaScriptOff, .notPermitted, .hookMissing, .hookTooNew, .failed: return rideSeen ? ready : idle
        }
    }

    /// The looks must come on time: macOS may not slow the app down (App Nap).
    public static func mustBeOnTime(_ interval: TimeInterval) -> Bool { interval <= ready }
}
