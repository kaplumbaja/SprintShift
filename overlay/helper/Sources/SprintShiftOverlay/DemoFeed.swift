import Foundation
import OverlayRules

/// `--demo`: plays the made-up ride through the real bar, without Chrome. The bar's buttons and
/// the shortcuts act on it (pause, R, gears, End).
@MainActor
final class DemoFeed {
    private var timer: Timer?
    private var rideSec = 0
    private var paused = false
    private var riseAt: Int?
    private var gearOffset = 0
    private var endAsked: Date?
    private let onUpdate: (BridgeStatus) -> Void

    init(onUpdate: @escaping (BridgeStatus) -> Void) { self.onUpdate = onUpdate }

    func start() {
        publish()
        var last = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if Date().timeIntervalSince(last) >= 1 {
                    last = Date()
                    if !self.paused { self.rideSec += 1 }
                }
                self.publish()
            }
        }
    }

    func run(_ cmd: String) {
        switch cmd {
        case "pauseToggle": paused.toggle()
        case "rpeRise" where !paused: riseAt = 2480 + rideSec
        case "gearUp": gearOffset += 1
        case "gearDown": gearOffset -= 1
        case "end":
            paused = true
            endAsked = Date()   // as SprintShift's End dialog: shown as ENDING for 3 s, then paused
        default: break
        }
        publish()
    }

    private func publish() {
        var phase: RideState.Phase = paused ? .paused : .riding
        if let asked = endAsked {
            if Date().timeIntervalSince(asked) < 3 { phase = .endQuestion } else { endAsked = nil }
        }
        var s = DemoRide.state(at: rideSec, phase: phase, riseAt: riseAt)
        s.gear += gearOffset
        onUpdate(.connected(s))
    }
}
