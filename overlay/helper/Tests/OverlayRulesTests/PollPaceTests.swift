import Testing
@testable import OverlayRules

@Suite struct PollPaceTests {
    func waiting(trainer: Bool, cadence: Double = 0, phase: RideState.Phase = .ready, rideView: Bool? = nil) -> BridgeStatus {
        var s = ride(phase: phase)
        s.devices.trainer = trainer
        s.cadence = cadence
        s.rideView = rideView
        return .connected(s)
    }

    @Test func fastDuringARide() {
        for phase in [RideState.Phase.riding, .paused, .stopped, .endQuestion, .planDone] {
            #expect(PollPace.interval(for: .connected(ride(phase: phase))) == PollPace.riding)
        }
        #expect(PollPace.interval(for: waiting(trainer: false, rideView: true)) == PollPace.riding)
    }

    @Test func readyForAPedalStart() {
        #expect(PollPace.interval(for: waiting(trainer: true)) == PollPace.ready)
        #expect(PollPace.interval(for: waiting(trainer: true, cadence: 60)) == PollPace.pedalling)
    }

    /// Pedals first seen at the slowest look, then the quick ones: the ride is noticed right after its start.
    @Test func aPedalStartIsNoticedInTime() {
        let pedalStartSec = 3.0
        #expect(PollPace.ready < pedalStartSec)
        #expect(PollPace.pedalling <= 0.5)
        // Even when the trainer connected right after an idle look
        #expect(PollPace.idle + PollPace.pedalling - pedalStartSec <= 2.5)
    }

    @Test func idleWhenPedallingStartsNothing() {
        #expect(PollPace.interval(for: waiting(trainer: false)) == PollPace.idle)
        #expect(PollPace.interval(for: waiting(trainer: true, cadence: 60, phase: .finished)) == PollPace.idle)
        #expect(PollPace.interval(for: .noTab) == PollPace.idle)
        #expect(PollPace.interval(for: .chromeNotRunning, rideSeen: true) == PollPace.chromeClosed)
    }

    @Test func problemsMidRideAreCheckedSooner() {
        #expect(PollPace.interval(for: .hookMissing) == PollPace.idle)
        #expect(PollPace.interval(for: .hookMissing, rideSeen: true) == PollPace.ready)
        #expect(PollPace.interval(for: .failed("not answering"), rideSeen: true) == PollPace.ready)
    }

    @Test func onTimeOnlyWhenARideRunsOrCanStart() {
        #expect(PollPace.mustBeOnTime(PollPace.riding) && PollPace.mustBeOnTime(PollPace.ready))
        #expect(!PollPace.mustBeOnTime(PollPace.idle) && !PollPace.mustBeOnTime(PollPace.chromeClosed))
    }
}
