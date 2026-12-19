import Testing
@testable import OverlayRules

@Suite struct RideStateTests {
    static let riding = """
    {"version":1,"phase":"riding","interval":{"index":0,"count":16,"timeLeftSec":296,"elapsedSec":4,"isFree":false},\
    "target":{"kind":"rpe","rpe":"2","rpeDescription":"Easy · nasal breathing, free talking","watts":150},"gear":8,"power":126,\
    "cadence":91,"hr":105,"ride":{"clockSec":4,"totalSec":3600},"next":{"durationSec":480,"kind":"rpe","rpe":"8-9","watts":390,\
    "description":"progressive to Zone 5","isSprint":false},"rpeRiseAvailable":false,"rpeRiseLoggedAt":null,\
    "devices":{"trainer":true,"click":false,"hr":true}}
    """

    @Test func decodesARidingState() throws {
        guard case .state(let s) = HookReading.decode(Self.riding) else { Issue.record("not decoded"); return }
        #expect(s.phase == .riding)
        #expect(s.interval?.timeLeftSec == 296)
        #expect(s.target?.rpe == "2")
        #expect(s.next?.watts == 390)
        #expect(s.devices.hr)
        #expect(s.hasRide)
    }

    @Test func decodesAReadyStateWithoutAWorkout() {
        let json = """
        {"version":1,"phase":"ready","interval":null,"target":null,"gear":8,"power":0,"cadence":0,"hr":null,\
        "ride":{"clockSec":0,"totalSec":0},"next":null,"rpeRiseAvailable":false,"rpeRiseLoggedAt":null,\
        "devices":{"trainer":false,"click":false,"hr":false}}
        """
        guard case .state(let s) = HookReading.decode(json) else { Issue.record("not decoded"); return }
        #expect(s.interval == nil && s.target == nil && s.hr == nil)
        #expect(!s.hasRide)
    }

    @Test func aReadyStateInTheRideViewHasARide() {
        let json = """
        {"version":1,"phase":"ready","rideView":true,"interval":{"index":0,"count":16,"timeLeftSec":300,"elapsedSec":0,"isFree":false},\
        "target":null,"gear":8,"power":0,"cadence":0,"hr":null,"ride":{"clockSec":0,"totalSec":3600},"next":null,\
        "rpeRiseAvailable":false,"rpeRiseLoggedAt":null,"devices":{"trainer":true,"click":true,"hr":true}}
        """
        guard case .state(let s) = HookReading.decode(json) else { Issue.record("not decoded"); return }
        #expect(s.hasRide)
        #expect(BarVisibility.shows(VisibilityInputs(status: .connected(s), chromeInFront: false)))
        #expect(!BarVisibility.shows(VisibilityInputs(status: .connected(s), chromeInFront: true)))
    }

    @Test func recognisesAMissingOrNewerHook() {
        #expect(HookReading.decode("nohook") == .hookMissing)
        #expect(HookReading.decode(#"{"version":2,"phase":"somethingNew"}"#) == .hookTooNew(2))
        #expect(HookReading.decode("garbage") == .unreadable)
    }
}
