import Foundation
import Testing
@testable import OverlayRules

/// A ride state like the hook's, with sensible defaults (a LIT ride, 18:40 left of interval 2/5).
func ride(phase: RideState.Phase = .riding, index: Int = 1, count: Int = 5, left: Int = 1120, elapsed: Int = 80, isFree: Bool = false,
          target: RideState.Target? = .init(kind: .rpe, rpe: "2", rpeDescription: "Easy · nasal breathing, free talking", watts: 150),
          next: RideState.Next? = .init(durationSec: 1200, kind: .rpe, rpe: "2-3", watts: 165, description: "steady, stay aerobic", isSprint: false),
          hr: Double? = 131, rise: Bool = true, riseAt: Int? = nil,
          trainer: Bool = true, hrOn: Bool = true) -> RideState {
    RideState(version: 1, phase: phase,
              interval: .init(index: index, count: count, timeLeftSec: left, elapsedSec: elapsed, isFree: isFree),
              target: target, gear: 8, power: 152, cadence: 86, hr: hr,
              ride: .init(clockSec: 2480, totalSec: 5400), next: next,
              rpeRiseAvailable: rise, rpeRiseLoggedAt: riseAt,
              devices: .init(trainer: trainer, click: true, hr: hrOn))
}

let t0 = Date(timeIntervalSince1970: 1_800_000_000)

func bar(_ s: RideState, now: Date = t0, readAt: Date = t0, stale: Bool = false, hovering: Bool = false, ask: Bool = false, memory: RideMemory? = nil) -> BarModel {
    var mem = memory ?? { var m = RideMemory(); m.observe(s, now: readAt); return m }()
    return DisplayRules.model(BarInputs(state: s, readAt: readAt, now: now, stale: stale, hovering: hovering, endQuestionOpen: ask), memory: &mem)
}

extension BarModel {
    var topText: [String] { top.map(\.text) }
    var secondText: [String]? { second?.map(\.text) }
    func tone(of text: String) -> Tone? {
        (top + (second ?? [])).flatMap(\.runs).first { $0.text == text }?.tone
    }
}

@Suite struct TopLineTests {
    @Test func showsEverythingAsTheMockup() {
        let m = bar(ride())
        #expect(m.topText == ["RIDING", "Interval 18:40 2/5", "Target RPE 2 ~150 W · Easy · nasal breathing, free talking",
                              "Gear 8", "152 W", "86 rpm", "131 bpm", "41:20 / 1:30:00"])
        #expect(m.tone(of: "RIDING") == .green)
        #expect(m.tone(of: "18:40") == .number)
        #expect(m.second == nil)
        #expect(!m.solid)
    }

    @Test func rpeRangeShowsBothFeels() {
        let t = RideState.Target(kind: .rpe, rpe: "3-4", rpeDescription: "3: Moderate · full sentences\n4: Somewhat hard · rhythmic breathing", watts: 200)
        #expect(bar(ride(target: t)).topText[2] == "Target RPE 3–4 ~200 W · 3: Moderate · full sentences → 4: Somewhat hard · rhythmic breathing")
        #expect(bar(ride(target: t)).top[2].runs.last?.scrolls == true)
    }

    @Test func ergShowsWattsWithoutDescription() {
        let t = RideState.Target(kind: .erg, rpe: nil, rpeDescription: "", watts: 290)
        #expect(bar(ride(target: t)).topText[2] == "Target ERG 290 W")
    }

    @Test func missingHeartRateIsADash() {
        #expect(bar(ride(hr: nil, hrOn: false)).topText.contains("— bpm"))
    }

    @Test func freeRideCountsUp() {
        let m = bar(ride(index: 5, count: 6, left: 60, elapsed: 312, isFree: true, next: nil))
        #expect(m.topText[1] == "Free ride 05:12")
        #expect(m.second == nil)   // open ended: no "LAST" line
    }

    @Test func stateWords() {
        #expect(bar(ride(phase: .paused)).topText[0] == "PAUSED")
        #expect(bar(ride(phase: .paused)).tone(of: "PAUSED") == .yellow)
        #expect(bar(ride(phase: .stopped)).topText[0] == "STOPPED")
        #expect(bar(ride(phase: .planDone)).topText[0] == "PLAN DONE")
    }
}

@Suite struct SecondLineTests {
    @Test func hiddenBeforeTheLast90Seconds() {
        #expect(bar(ride(left: 91, elapsed: 1109)).second == nil)
    }

    @Test func shownInTheLast90SecondsAndSolid() {
        let m = bar(ride(left: 72, elapsed: 1128))
        #expect(m.secondText == ["NEXT", "20:00 RPE 2–3 ~165 W", "steady, stay aerobic"])
        #expect(m.topText[1] == "Interval 01:12 2/5")
        #expect(m.solid)
    }

    @Test func shortIntervalsShowItAllTheTime() {
        let m = bar(ride(left: 85, elapsed: 5))   // a 1:30 interval
        #expect(m.second != nil)
        let longer = bar(ride(left: 85, elapsed: 6))   // 1:31
        #expect(longer.second != nil)   // in its last 1:30 anyway
        #expect(bar(ride(left: 95, elapsed: 5)).second == nil)   // 1:40, not yet
    }

    @Test func sprintCountdownInPink() {
        let sprint = RideState.Next(durationSec: 10, kind: .rpe, rpe: "10", watts: 840, description: "sprint", isSprint: true)
        let m = bar(ride(left: 4, elapsed: 26, next: sprint))
        #expect(m.secondText?.first == "SPRINT IN 4s")
        #expect(m.tone(of: "SPRINT IN 4s") == .pink)
        #expect(bar(ride(left: 11, elapsed: 19, next: sprint)).secondText?.first == "NEXT")
    }

    @Test func pinkBorderTheLast15SecondsBeforeAHardInterval() {
        func next(hard: Bool?, sprint: Bool = false) -> RideState.Next {
            .init(durationSec: 240, kind: .rpe, rpe: "8", watts: 350, description: "", isSprint: sprint, isHard: hard)
        }
        #expect(!bar(ride(left: 16, next: next(hard: true))).pinkBorder)
        #expect(bar(ride(left: 15, next: next(hard: true))).pinkBorder)
        #expect(bar(ride(left: 1, next: next(hard: true))).pinkBorder)
        #expect(bar(ride(phase: .paused, left: 10, next: next(hard: true))).pinkBorder)
        #expect(!bar(ride(left: 10, next: next(hard: false))).pinkBorder)
        #expect(!bar(ride(left: 10, next: nil)).pinkBorder)
        #expect(!bar(ride(left: 10, next: next(hard: true)), stale: true).pinkBorder)
        // An older page doesn't say which intervals are hard: only sprints then
        #expect(!bar(ride(left: 10, next: next(hard: nil))).pinkBorder)
        #expect(bar(ride(left: 10, next: next(hard: nil, sprint: true))).pinkBorder)
        // The green of a new interval comes first
        let short = bar(ride(left: 8, elapsed: 2, next: next(hard: true)))
        #expect(short.greenBorder && !short.pinkBorder)
    }

    @Test func ergNext() {
        let erg = RideState.Next(durationSec: 480, kind: .erg, rpe: nil, watts: 315, description: "at 105% FTP erg", isSprint: false)
        #expect(bar(ride(left: 60, elapsed: 120, next: erg)).secondText == ["NEXT", "08:00 ERG 315 W", "at 105% FTP erg"])
    }

    @Test func lastInterval() {
        #expect(bar(ride(index: 4, left: 60, elapsed: 540, next: nil)).secondText == ["LAST", "finish strong"])
        #expect(bar(ride(index: 4, left: 600, elapsed: 0, next: nil)).second == nil)
    }
}

@Suite struct HighlightTests {
    @Test func countdownYellowInTheLast10Seconds() {
        #expect(bar(ride(left: 10, elapsed: 50)).tone(of: "00:10") == .yellow)
        #expect(bar(ride(left: 11, elapsed: 50)).tone(of: "00:11") == .number)
        #expect(bar(ride(phase: .paused, left: 8, elapsed: 50)).tone(of: "00:08") == .number)   // paused: not counting
    }

    @Test func newIntervalGreenForFiveSeconds() {
        let m = bar(ride(left: 1196, elapsed: 4))
        #expect(m.greenBorder && m.solid)
        #expect(m.tone(of: "2") == .green)
        let later = bar(ride(left: 1195, elapsed: 5))
        #expect(!later.greenBorder && !later.solid)
    }

    @Test func attentionStatesAreSolid() {
        for p in [RideState.Phase.paused, .stopped, .planDone, .endQuestion] {
            #expect(bar(ride(phase: p)).solid, "\(p)")
        }
    }
}

@Suite struct ButtonTests {
    @Test func noButtonsWithoutTheMouse() {
        let m = bar(ride())
        #expect(m.rButton == nil && m.buttons.isEmpty)
    }

    @Test func hoverShowsRPauseEndAndTurnsSolid() {
        let m = bar(ride(), hovering: true)
        #expect(m.rButton == .rpeRise)
        #expect(m.buttons == [.pause, .endAsk])
        #expect(m.solid)
    }

    @Test func noROnHiitAndSit() {
        let m = bar(ride(rise: false), hovering: true)
        #expect(m.rButton == nil)
        #expect(m.buttons == [.pause, .endAsk])
    }

    @Test func pausedAlwaysShowsResumeAndEnd() {
        let m = bar(ride(phase: .paused))
        #expect(m.buttons == [.resume, .endAsk])
    }

    @Test func endQuestionReplacesTheButtons() {
        let m = bar(ride(), ask: true)
        #expect(m.question == "End the ride?")
        #expect(m.buttons == [.endYes, .endNo])
        #expect(m.rButton == .rpeRise)   // numbers and R stay
        #expect(m.solid)
    }

    @Test func planDoneShowsKeepRidingAndEnd() {
        let m = bar(ride(phase: .planDone, left: 0, elapsed: 600, next: nil))
        #expect(m.buttons == [.keepRiding, .endNow])
        #expect(m.second == nil)
    }

    @Test func commands() {
        #expect(BarButton.pause.command == "pauseToggle" && BarButton.resume.command == "pauseToggle")
        #expect(BarButton.endAsk.command == nil && BarButton.endNo.command == nil)
        #expect(BarButton.endYes.command == "end" && BarButton.endNow.command == "end")
        #expect(BarButton.rpeRise.command == "rpeRise" && BarButton.keepRiding.command == "keepRiding")
    }

    @Test func hoverLingersOneSecond() {
        var h = HoverState()
        #expect(!h.active(at: t0))
        h.enter()
        #expect(h.active(at: t0))
        h.leave(at: t0)
        #expect(h.active(at: t0.addingTimeInterval(0.9)))
        #expect(!h.active(at: t0.addingTimeInterval(1.0)))
    }
}

@Suite struct MemoryTests {
    @Test func rTickForThreeSecondsAfterAPress() {
        var mem = RideMemory()
        mem.observe(ride(riseAt: nil), now: t0)
        let pressed = ride(riseAt: 2400)
        mem.observe(pressed, now: t0.addingTimeInterval(1))
        let during = bar(pressed, now: t0.addingTimeInterval(3.9), readAt: t0.addingTimeInterval(3.9), memory: mem)
        #expect(during.rButton == .rpeRiseDone && during.solid)
        let after = bar(pressed, now: t0.addingTimeInterval(4), readAt: t0.addingTimeInterval(4), memory: mem)
        #expect(after.rButton == nil && !after.solid)
    }

    @Test func noTickForARiseFromBeforeTheBarStarted() {
        var mem = RideMemory()
        mem.observe(ride(riseAt: 1200), now: t0)
        #expect(!mem.riseTickShowing(at: t0))
    }

    @Test func deviceLostOnlyAfterItWasConnected() {
        var mem = RideMemory()
        mem.observe(ride(hr: nil, hrOn: false), now: t0)   // riding without an HR strap
        let noStrap = bar(ride(hr: nil, hrOn: false), memory: mem)
        #expect(!noStrap.solid && !noStrap.topText.contains("HR lost"))
        mem.observe(ride(trainer: false, hrOn: false), now: t0)
        let lost = bar(ride(trainer: false, hrOn: false), memory: mem)
        #expect(lost.topText[1] == "Trainer lost" && lost.solid)
        var both = RideMemory()
        both.observe(ride(), now: t0)
        both.observe(ride(trainer: false, hrOn: false), now: t0)
        #expect(bar(ride(trainer: false, hrOn: false), memory: both).topText[1] == "Trainer and HR lost")
    }

    @Test func aNewRideStartsClean() {
        var mem = RideMemory()
        mem.observe(ride(), now: t0)
        mem.observe(ride(phase: .finished), now: t0)
        mem.observe(ride(trainer: false), now: t0)
        #expect(!mem.lost(ride(trainer: false)).trainer)
    }

    @Test func countdownRunsOnBetweenReadingsAndNeverJumpsBack() {
        var mem = RideMemory()
        let s = ride(left: 100, elapsed: 20)
        mem.observe(s, now: t0)
        var m = mem
        func step(_ st: RideState, read: Double, now: Double) -> Int {
            _ = DisplayRules.model(BarInputs(state: st, readAt: t0.addingTimeInterval(read), now: t0.addingTimeInterval(now)), memory: &m)
            return m.shownTimeLeft ?? -1
        }
        #expect(step(s, read: 0, now: 0) == 100)
        #expect(step(s, read: 0, now: 1.2) == 99)        // late reading: counts down itself
        #expect(step(s, read: 0, now: 5) == 98)          // but at most 2 s ahead
        #expect(step(ride(left: 99, elapsed: 21), read: 5, now: 5) == 98)   // a reading 1 s behind: no jump back
        #expect(step(ride(left: 300, elapsed: 0, isFree: false), read: 6, now: 6) == 300)   // a jump: taken as it is
        #expect(step(ride(phase: .paused, left: 300, elapsed: 0), read: 6, now: 9) == 300)  // paused: no counting
    }

    @Test func staleGreysTheNumbers() {
        let m = bar(ride(left: 5, elapsed: 50), stale: true)
        #expect(m.note == "SprintShift not responding")
        #expect(m.tone(of: "00:05") == .grey && m.tone(of: "152") == .grey)
        #expect(m.solid)
    }
}

@Suite struct FormatTests {
    @Test func clocks() {
        #expect(Format.clock(72) == "01:12")
        #expect(Format.clock(1120) == "18:40")
        #expect(Format.clock(3900) == "1:05:00")
        #expect(Format.rideTime(2480) == "41:20")
        #expect(Format.rideTime(5400) == "1:30:00")
        #expect(Format.rideTime(307) == "5:07")
    }

    @Test func descriptions() {
        #expect(Format.rpeDescription("Super hard · 1–3 words, fast breathing") == "Super hard · 1–3 words, fast breathing")
        #expect(Format.rpeDescription("3: Moderate · full sentences\n4: Somewhat hard · rhythmic breathing") == "3: Moderate · full sentences → 4: Somewhat hard · rhythmic breathing")
        #expect(Format.rpe("8-9") == "8–9")
    }
}
