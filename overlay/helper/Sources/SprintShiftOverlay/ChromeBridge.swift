import AppKit
import Carbon
import OverlayRules

/// What the bridge found on its last look at Chrome.
enum BridgeStatus: Sendable, Equatable {
    case chromeNotRunning
    case noTab
    case javaScriptOff
    case notPermitted
    case hookMissing
    case hookTooNew(Int)
    case connected(RideState)
    case failed(String)

    var message: String {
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
}

/// The only link to SprintShift: AppleScript to Chrome, reading `SprintShiftOverlay.state()`
/// and sending `SprintShiftOverlay.run(…)`. Every call runs on its own serial queue.
final class ChromeBridge: @unchecked Sendable {
    static let chromeBundleID = "com.google.Chrome"

    private let queue = DispatchQueue(label: "sprintshift.overlay.chrome")
    private var script: NSAppleScript?          // used only on `queue`
    private var tab: (window: NSAppleEventDescriptor, tab: NSAppleEventDescriptor)?  // used only on `queue`

    private static let readJS = "(function(){var o=window.SprintShiftOverlay;return o?JSON.stringify(o.state()):'nohook';})()"

    private static let source = """
    on listTabs()
        with timeout of 2 seconds
            tell application id "com.google.Chrome"
                set out to {}
                repeat with w in windows
                    set wid to id of w
                    repeat with t in tabs of w
                        if (URL of t) contains "sprintshift" then set end of out to {wid, id of t}
                    end repeat
                end repeat
                return out
            end tell
        end timeout
    end listTabs

    on runJS(wid, tid, js)
        with timeout of 2 seconds
            tell application id "com.google.Chrome"
                return execute (tab id tid of window id wid) javascript js
            end tell
        end timeout
    end runJS

    on bringToFront(wid, tid)
        with timeout of 2 seconds
            tell application id "com.google.Chrome"
                set w to window id wid
                set i to 1
                repeat with t in tabs of w
                    if id of t is tid then exit repeat
                    set i to i + 1
                end repeat
                set active tab index of w to i
                set index of w to 1
                activate
            end tell
        end timeout
    end bringToFront
    """

    static var chromeIsRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: chromeBundleID).isEmpty
    }

    /// Reads the ride. `done` is called on the main actor.
    func read(_ done: @escaping @MainActor @Sendable (BridgeStatus) -> Void) {
        queue.async {
            let status = self.readNow()
            Task { @MainActor in done(status) }
        }
    }

    /// Sends one command; for `end`, Chrome then comes to the front on the SprintShift tab.
    func run(_ command: String, _ done: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        queue.async {
            var ok = false
            if Self.chromeIsRunning, let t = self.tab {
                let js = "String(window.SprintShiftOverlay ? window.SprintShiftOverlay.run(\(Self.jsString(command))) : false)"
                ok = (try? self.call("runJS", [t.window, t.tab, NSAppleEventDescriptor(string: js)]))?.stringValue == "true"
                if command == "end" { _ = try? self.call("bringToFront", [t.window, t.tab]) }
            }
            if let done { Task { @MainActor in done(ok) } }
        }
    }

    /// Brings Chrome to the front on the SprintShift tab.
    func showSprintShift() {
        queue.async {
            guard Self.chromeIsRunning, let t = self.tab else { return }
            _ = try? self.call("bringToFront", [t.window, t.tab])
        }
    }

    // MARK: - On `queue` only

    private func readNow() -> BridgeStatus {
        // A tell to Chrome would launch it: never call it when it isn't running
        guard Self.chromeIsRunning else { tab = nil; return .chromeNotRunning }
        do {
            if let t = tab {
                do {
                    let reading = try readTab(t)
                    if case .state = reading { return status(for: reading) }
                } catch let e as ScriptError where e.isPermissionOrSetting {
                    throw e
                } catch {
                    // The tab was closed, moved or reloaded: look again below
                }
                tab = nil
            }
            return try scanTabs()
        } catch let e as ScriptError {
            if e.number == -1743 { return .notPermitted }
            if e.isJavaScriptOff { return .javaScriptOff }
            if e.number == -600 { tab = nil; return .chromeNotRunning }
            return .failed(e.message)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Looks through every SprintShift tab; prefers one with a ride.
    private func scanTabs() throws -> BridgeStatus {
        let list = try call("listTabs", [])
        guard list.numberOfItems > 0 else { return .noTab }
        var best: (tab: (NSAppleEventDescriptor, NSAppleEventDescriptor), reading: HookReading)?
        for i in 1...list.numberOfItems {
            guard let pair = list.atIndex(i), pair.numberOfItems == 2,
                  let w = pair.atIndex(1), let t = pair.atIndex(2) else { continue }
            let reading: HookReading
            do { reading = try readTab((w, t)) } catch let e as ScriptError where e.isPermissionOrSetting { throw e } catch { continue }
            if case .state(let s) = reading, s.hasRide { best = ((w, t), reading); break }
            if best == nil || rank(reading) > rank(best!.reading) { best = ((w, t), reading) }
        }
        guard let best else { return .noTab }
        if case .state = best.reading { tab = (best.tab.0, best.tab.1) } else { tab = nil }
        return status(for: best.reading)
    }

    private func rank(_ r: HookReading) -> Int {
        switch r { case .state: return 3; case .hookTooNew: return 2; case .hookMissing: return 1; case .unreadable: return 0 }
    }

    private func status(for reading: HookReading) -> BridgeStatus {
        switch reading {
        case .state(let s): return .connected(s)
        case .hookMissing: return .hookMissing
        case .hookTooNew(let v): return .hookTooNew(v)
        case .unreadable: return .failed("SprintShift answered something unreadable")
        }
    }

    private func readTab(_ t: (window: NSAppleEventDescriptor, tab: NSAppleEventDescriptor)) throws -> HookReading {
        let answer = try call("runJS", [t.window, t.tab, NSAppleEventDescriptor(string: Self.readJS)])
        return HookReading.decode(answer.stringValue ?? "")
    }

    struct ScriptError: Error {
        var number: Int
        var message: String
        var isJavaScriptOff: Bool { message.localizedCaseInsensitiveContains("JavaScript") && message.localizedCaseInsensitiveContains("Apple") }
        var isPermissionOrSetting: Bool { number == -1743 || isJavaScriptOff }
    }

    private func call(_ handler: String, _ args: [NSAppleEventDescriptor]) throws -> NSAppleEventDescriptor {
        if script == nil {
            let s = NSAppleScript(source: Self.source)
            var err: NSDictionary?
            guard let s, s.compileAndReturnError(&err) else {
                throw ScriptError(number: (err?[NSAppleScript.errorNumber] as? Int) ?? 0,
                                  message: (err?[NSAppleScript.errorMessage] as? String) ?? "could not compile the script")
            }
            script = s
        }
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite),
                                           eventID: AEEventID(kASSubroutineEvent),
                                           targetDescriptor: nil,
                                           returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        event.setDescriptor(NSAppleEventDescriptor(string: handler.lowercased()), forKeyword: AEKeyword(keyASSubroutineName))
        let list = NSAppleEventDescriptor.list()
        for (i, a) in args.enumerated() { list.insert(a, at: i + 1) }
        event.setDescriptor(list, forKeyword: keyDirectObject)
        var err: NSDictionary?
        let result = script!.executeAppleEvent(event, error: &err)
        if let err {
            throw ScriptError(number: (err[NSAppleScript.errorNumber] as? Int) ?? 0,
                              message: (err[NSAppleScript.errorMessage] as? String) ?? "unknown error")
        }
        return result
    }

    private static func jsString(_ s: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [s])
        let arr = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(arr.dropFirst().dropLast())
    }
}
