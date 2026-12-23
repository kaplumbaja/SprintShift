import AppKit
import Carbon
import OverlayRules

/// The only link to SprintShift: AppleScript to Chrome, reading `SprintShiftOverlay.state()`
/// and sending `SprintShiftOverlay.run(…)`. Every call runs on its own serial queue.
final class ChromeBridge: @unchecked Sendable {
    static let chromeBundleID = "com.google.Chrome"

    private let queue = DispatchQueue(label: "sprintshift.overlay.chrome")
    private var script: NSAppleScript?          // used only on `queue`
    private var tab: (window: NSAppleEventDescriptor, tab: NSAppleEventDescriptor)?  // used only on `queue`

    /// Chrome runs AppleScript's JavaScript in an isolated world: it shares the page's elements but
    /// not its variables, so it can't see `window.SprintShiftOverlay`. A script element runs in the
    /// page itself: it calls the hook and leaves the answer in an attribute, which is read and removed.
    static func inPage(_ pageCode: String) -> String {
        let key = "data-sprintshift-overlay"
        let inner = "(function(){var d=document.documentElement,o=window.SprintShiftOverlay,r;"
            + "try{r=o?(\(pageCode)):'nohook'}catch(e){r='error'}d.setAttribute('\(key)',r)})()"
        return "(function(){var d=document.documentElement,s=document.createElement('script');"
            + "s.textContent=\(jsString(inner));d.appendChild(s);s.remove();"
            + "var r=d.getAttribute('\(key)');d.removeAttribute('\(key)');return r===null?'noscript':r})()"
    }

    private static let readJS = inPage("JSON.stringify(Object.assign({},o.state(),{pageVisible:document.visibilityState==='visible'}))")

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

    /// Reads the ride. `allTabs`: without a ride in the known tab, look for one in the others too.
    /// `done` is called on the main actor.
    func read(allTabs: Bool = false, _ done: @escaping @MainActor @Sendable (BridgeStatus) -> Void) {
        queue.async {
            let status = self.readNow(allTabs: allTabs)
            Task { @MainActor in done(status) }
        }
    }

    /// Sends one command; for `end`, Chrome then comes to the front on the SprintShift tab.
    func run(_ command: String, _ done: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        queue.async {
            var ok = false
            if Self.chromeIsRunning, let t = self.tab {
                let js = Self.inPage("String(o.run(\(Self.jsString(command))))")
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

    private func readNow(allTabs: Bool) -> BridgeStatus {
        // A tell to Chrome would launch it: never call it when it isn't running
        guard Self.chromeIsRunning else { tab = nil; return .chromeNotRunning }
        if let t = tab {
            do {
                let reading = try readTab(t)
                if case .state(let s) = reading, s.hasRide || !allTabs { return status(for: reading) }
            } catch let e as ScriptError {
                if let s = e.status, s.stopsHere { return s }
            } catch {}
            tab = nil   // closed, moved or reloaded, or the ride may be in another tab: look again
        }
        do {
            return try scanTabs()
        } catch let e as ScriptError {
            return e.status ?? .noTab
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Looks through every SprintShift tab; prefers one with a ride, then one where pedalling could start one.
    private func scanTabs() throws -> BridgeStatus {
        let list = try call("listTabs", [])
        scanNote("SprintShift tabs in Chrome: \(list.numberOfItems)")
        guard list.numberOfItems > 0 else { return .noTab }
        var best: (tab: (NSAppleEventDescriptor, NSAppleEventDescriptor), reading: HookReading)?
        for i in 1...list.numberOfItems {
            guard let pair = list.atIndex(i), pair.numberOfItems == 2,
                  let w = pair.atIndex(1), let t = pair.atIndex(2) else { continue }
            let reading: HookReading
            do { reading = try readTab((w, t)) } catch let e as ScriptError where e.status?.stopsHere == true { throw e } catch {
                if let e = error as? ScriptError { scanNote("tab \(i): error \(e.number) \(e.message)") }
                continue
            }
            scanNote("tab \(i): \(reading.logText)")
            if case .state(let s) = reading, s.hasRide { best = ((w, t), reading); break }
            if best == nil || rank(reading) > rank(best!.reading) { best = ((w, t), reading) }
        }
        guard let best else { return .noTab }
        if case .state = best.reading { tab = (best.tab.0, best.tab.1) } else { tab = nil }
        return status(for: best.reading)
    }

    private func rank(_ r: HookReading) -> Int {
        switch r { case .state(let s): return PollPace.mustBeOnTime(PollPace.interval(for: .connected(s))) ? 4 : 3; case .hookTooNew: return 2; case .hookMissing: return 1; case .unreadable: return 0 }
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
        let reading = HookReading.decode(answer.stringValue ?? "")
        return reading
    }
    private var lastScanNotes: Set<String> = []
    /// Logs what a tab scan found, once per distinct line.
    private func scanNote(_ text: String) {
        guard !lastScanNotes.contains(text) else { return }
        lastScanNotes.insert(text)
        overlayLog.notice("scan: \(text, privacy: .public)")
    }

    struct ScriptError: Error {
        var number: Int
        var message: String
        var status: BridgeStatus? { BridgeStatus.fromScriptError(number: number, message: message) }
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

    static func jsString(_ s: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [s])
        let arr = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(arr.dropFirst().dropLast())
    }
}

private extension BridgeStatus {
    /// A problem that no other tab would solve: report it as it is.
    var stopsHere: Bool {
        switch self {
        case .notPermitted, .javaScriptOff, .chromeNotRunning: return true
        default: return false
        }
    }
}

private extension HookReading {
    var logText: String {
        switch self {
        case .state(let s): return "hook v\(s.version), phase \(s.phase.rawValue)"
        case .hookMissing: return "no hook"
        case .hookTooNew(let v): return "hook v\(v) (too new)"
        case .unreadable: return "unreadable answer"
        }
    }
}
