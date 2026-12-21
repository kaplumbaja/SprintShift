import Foundation
import OverlayRules

/// Reads `state()` as often as `PollPace` says: every 250 ms while a ride exists, seldom while none
/// can start by itself. One reading at a time; after 3 s without an answer the last values are
/// marked as not responding.
@MainActor
final class Poller {
    private let bridge: ChromeBridge
    private let onUpdate: (BridgeStatus, _ stale: Bool) -> Void
    private var timer: Timer?
    private var inFlightSince: Date?
    private var lookAgain = false          // asked to look while a reading was under way
    private var rideSeen = false           // a ride was running at the last good reading
    private var activity: NSObjectProtocol?
    private(set) var status: BridgeStatus = .chromeNotRunning

    init(bridge: ChromeBridge, onUpdate: @escaping (BridgeStatus, Bool) -> Void) {
        self.bridge = bridge
        self.onUpdate = onUpdate
    }

    func start() { schedule(after: 0) }

    private func schedule(after delay: TimeInterval, allTabs: Bool = false) {
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(allTabs: allTabs) }
        }
        // Lets macOS bundle the idle looks with other work
        if !PollPace.mustBeOnTime(delay) { t.tolerance = delay / 10 }
        timer = t
    }

    private func tick(allTabs: Bool = false) {
        if let since = inFlightSince {
            // Still waiting for Chrome: say so after 3 s, keep the last values
            if Date().timeIntervalSince(since) > 3 { onUpdate(status, true) }
            schedule(after: 0.25)
            return
        }
        timer?.invalidate()
        inFlightSince = Date()
        bridge.read(allTabs: allTabs) { [weak self] status in self?.answered(status) }
    }

    private func answered(_ status: BridgeStatus) {
        inFlightSince = nil
        self.status = status
        if let s = status.state { rideSeen = s.hasRide } else if status == .noTab || status == .chromeNotRunning { rideSeen = false }
        let interval = PollPace.interval(for: status, rideSeen: rideSeen)
        keepOnTime(PollPace.mustBeOnTime(interval))
        onUpdate(status, false)
        if lookAgain {
            lookAgain = false
            tick(allTabs: true)
        } else {
            // The next ride may start in another tab than the last one
            schedule(after: interval, allTabs: !PollPace.mustBeOnTime(interval))
        }
    }

    /// Keeps macOS from slowing the app down (App Nap) while a ride runs or could start by pedalling.
    /// The Mac may still go to sleep.
    private func keepOnTime(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Following a SprintShift ride")
        } else if !on, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }

    /// Something happened that may go with a new ride (Chrome started, or was just left; the Mac
    /// woke up): look at every SprintShift tab now. A reading under way may be too old, so look after it.
    func lookNow() {
        if inFlightSince == nil { tick(allTabs: true) } else { lookAgain = true }
    }

    /// Read again right away (after a command), so its effect shows at once.
    func refreshSoon() { if inFlightSince == nil { schedule(after: 0.05) } }
}
