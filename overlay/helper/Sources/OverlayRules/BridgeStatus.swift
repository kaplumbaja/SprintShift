import Foundation

/// What the helper found on its last look at Chrome.
public enum BridgeStatus: Sendable, Equatable {
    case chromeNotRunning
    case noTab
    case javaScriptOff
    case notPermitted
    case hookMissing
    case hookTooNew(Int)
    case connected(RideState)
    case failed(String)

    /// The text on the bar and in the menu.
    public var message: String {
        switch self {
        case .chromeNotRunning: return "Chrome is not running"
        case .noTab: return "No SprintShift tab open in Chrome"
        case .javaScriptOff: return "Turn on Chrome → View → Developer → Allow JavaScript from Apple Events"
        case .notPermitted: return "Allow SprintShift Overlay in System Settings → Privacy & Security → Automation"
        case .hookMissing: return "Reload SprintShift"
        case .hookTooNew: return "Update SprintShift Overlay"
        case .connected: return "Connected to SprintShift"
        case .failed(let text): return "Chrome: \(text)"
        }
    }

    public var state: RideState? {
        if case .connected(let s) = self { return s }
        return nil
    }

    /// Sorts an AppleScript error from Chrome. nil: the tab is gone or moved, so look for it again.
    public static func fromScriptError(number: Int, message: String) -> BridgeStatus? {
        switch number {
        case -1743: return .notPermitted                    // errAEEventNotPermitted: macOS permission declined
        case -600: return .chromeNotRunning                 // procNotFound: Chrome quit meanwhile
        case -1728, -1719, -10006: return nil               // the tab or window is gone or moved
        default:
            if isJavaScriptOff(message) { return .javaScriptOff }
            if number == -1712 { return .failed("not answering") }   // errAETimeout
            return .failed(message)
        }
    }

    /// Chrome's own wording when "Allow JavaScript from Apple Events" is off.
    public static func isJavaScriptOff(_ message: String) -> Bool {
        message.localizedCaseInsensitiveContains("JavaScript") && message.localizedCaseInsensitiveContains("Apple")
    }
}
