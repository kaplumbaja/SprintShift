import Foundation

public struct VisibilityInputs: Sendable {
    public var status: BridgeStatus
    public var chromeInFront: Bool
    public var hiddenByUser: Bool          // ⌃⌥B or Hide bar
    public var rideSeen: Bool              // a ride was running at the last good reading
    public var demo: Bool

    public init(status: BridgeStatus, chromeInFront: Bool, hiddenByUser: Bool = false, rideSeen: Bool = false, demo: Bool = false) {
        self.status = status; self.chromeInFront = chromeInFront; self.hiddenByUser = hiddenByUser
        self.rideSeen = rideSeen; self.demo = demo
    }
}

/// When the bar is on screen: a ride exists, SprintShift itself is not in front, and the user hasn't hidden it.
/// Chrome in front with another tab, or with SprintShift on another Space, doesn't hide the bar.
public enum BarVisibility {
    public static func shows(_ x: VisibilityInputs) -> Bool {
        if x.hiddenByUser { return false }
        if x.demo { return true }
        // Never the bar and SprintShift at the same time (unknown counts as visible)
        if x.chromeInFront && x.status.state?.pageVisible != false { return false }
        switch x.status {
        case .connected(let s): return s.hasRide
        // Setup problems with a SprintShift tab open: say what to do, even before the first ride
        case .javaScriptOff, .hookTooNew: return true
        // Only interesting while riding (an old tab without the hook is normal otherwise)
        case .hookMissing, .notPermitted, .failed: return x.rideSeen
        case .chromeNotRunning, .noTab: return false
        }
    }
}
