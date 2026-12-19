import Foundation
import OverlayRules

/// Reads `state()` every 250 ms while a ride exists, every 2 s otherwise. One reading at a time;
/// after 3 s without an answer the last values are marked as not responding.
@MainActor
final class Poller {
    private let bridge: ChromeBridge
    private let onUpdate: (BridgeStatus, _ stale: Bool) -> Void
    private var timer: Timer?
    private var inFlightSince: Date?
    private var lastAnswer = Date()
    private(set) var status: BridgeStatus = .chromeNotRunning

    init(bridge: ChromeBridge, onUpdate: @escaping (BridgeStatus, Bool) -> Void) {
        self.bridge = bridge
        self.onUpdate = onUpdate
    }

    func start() { schedule(after: 0) }

    private var interval: TimeInterval {
        if case .connected(let s) = status, s.hasRide { return 0.25 }
        return 2
    }

    private func schedule(after delay: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        if let since = inFlightSince {
            // Still waiting for Chrome: say so after 3 s, keep the last values
            if Date().timeIntervalSince(since) > 3 { onUpdate(status, true) }
            schedule(after: 0.25)
            return
        }
        inFlightSince = Date()
        bridge.read { [weak self] status in
            guard let self else { return }
            self.inFlightSince = nil
            self.lastAnswer = Date()
            self.status = status
            self.onUpdate(status, false)
            self.schedule(after: self.interval)
        }
    }

    /// Read again right away (after a command), so its effect shows at once.
    func refreshSoon() { if inFlightSince == nil { schedule(after: 0.05) } }
}
