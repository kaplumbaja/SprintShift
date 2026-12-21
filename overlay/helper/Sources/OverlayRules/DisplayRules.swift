import Foundation

/// What the bar remembers between readings: the countdown it showed, the last RPE rise,
/// and which devices were connected during this ride.
public struct RideMemory: Sendable, Equatable {
    public static let riseTickSeconds: TimeInterval = 3

    var riseIndex: Int?
    var seenReading = false
    public private(set) var riseTickUntil: Date?
    var trainerSeen = false
    var hrSeen = false
    var shownIndex: Int?
    var shownTimeLeft: Int?

    public init() {}

    /// Called once for every new reading.
    public mutating func observe(_ s: RideState, now: Date) {
        if !s.hasRide {
            // No ride (or it is over): a later ride starts with a clean slate
            self = RideMemory()
            riseIndex = s.rpeRiseLoggedAt
            seenReading = true
            return
        }
        if seenReading, let i = s.rpeRiseLoggedAt, i != riseIndex { riseTickUntil = now.addingTimeInterval(Self.riseTickSeconds) }
        riseIndex = s.rpeRiseLoggedAt
        seenReading = true
        if s.devices.trainer { trainerSeen = true }
        if s.devices.hr { hrSeen = true }
    }

    /// Devices that were connected during this ride and aren't now.
    public func lost(_ s: RideState) -> (trainer: Bool, hr: Bool) {
        (trainerSeen && !s.devices.trainer, hrSeen && !s.devices.hr)
    }

    public func riseTickShowing(at now: Date) -> Bool {
        riseTickUntil.map { now < $0 } ?? false
    }

    /// The interval timer to show. While riding it counts down by itself from the last reading
    /// (at most 2 s ahead), and it never goes back up by a second or less, so a late reading
    /// can't make it jump back and forth. A bigger change (a jump in the graph) is taken as it is.
    mutating func timeLeft(_ s: RideState, readAt: Date, now: Date) -> Int {
        guard let i = s.interval else { return 0 }
        var t = i.timeLeftSec
        if s.phase == .riding {
            let ahead = min(2, max(0, Int(now.timeIntervalSince(readAt))))
            t = max(0, t - ahead)
        }
        if shownIndex == i.index, let shown = shownTimeLeft, t > shown, t - shown <= 1 {
            t = shown
        }
        shownIndex = i.index
        shownTimeLeft = t
        return t
    }
}

/// Mouse over the bar, with the 1 s linger after it leaves.
public struct HoverState: Sendable, Equatable {
    public static let lingerSeconds: TimeInterval = 1
    public var inside = false
    public var leftAt: Date?
    public init() {}
    public mutating func enter() { inside = true; leftAt = nil }
    public mutating func leave(at now: Date) { inside = false; leftAt = now }
    public func active(at now: Date) -> Bool {
        inside || (leftAt.map { now.timeIntervalSince($0) < Self.lingerSeconds } ?? false)
    }
}

public struct BarInputs: Sendable {
    public var state: RideState
    public var readAt: Date
    public var now: Date
    public var stale: Bool
    public var hovering: Bool
    public var endQuestionOpen: Bool   // the bar's own "End the ride? Yes / No"

    public init(state: RideState, readAt: Date, now: Date, stale: Bool = false, hovering: Bool = false, endQuestionOpen: Bool = false) {
        self.state = state; self.readAt = readAt; self.now = now
        self.stale = stale; self.hovering = hovering; self.endQuestionOpen = endQuestionOpen
    }
}

/// Every rule of chapter 1, and only here: state + clock → what the bar shows.
public enum DisplayRules {
    /// The second line shows during the last 1:30, or all through intervals of 1:30 or less.
    public static let nextLineSeconds = 90
    public static let countdownWarnSeconds = 10
    public static let newIntervalSeconds = 5
    public static let sprintSoonSeconds = 10
    public static let hardSoonSeconds = 15

    public static func model(_ x: BarInputs, memory: inout RideMemory) -> BarModel {
        let s = x.state
        var m = BarModel()
        let lost = memory.lost(s)
        let tick = memory.riseTickShowing(at: x.now)
        let left = memory.timeLeft(s, readAt: x.readAt, now: x.now)
        let interval = s.interval
        let isFree = interval?.isFree ?? false
        let duration = interval.map { $0.elapsedSec + $0.timeLeftSec } ?? 0
        let moving = s.phase == .riding || s.phase == .stopped || s.phase == .paused
        let lastStretch = interval != nil && !isFree && moving && (left <= nextLineSeconds || duration <= nextLineSeconds)
        let newInterval = s.phase == .riding && interval != nil && !isFree && (interval!.elapsedSec < newIntervalSeconds)
        let num: Tone = x.stale ? .grey : .number

        // --- Top line ---
        m.top.append(Segment([stateRun(s.phase)]))
        if lost.trainer || lost.hr {
            let what = lost.trainer && lost.hr ? "Trainer and HR lost" : lost.trainer ? "Trainer lost" : "HR lost"
            m.top.append(Segment([Run(what, .yellow)]))
        }
        if let i = interval {
            if isFree {
                m.top.append(Segment([Run("Free ride ", .label), Run(Format.clock(i.elapsedSec), num)]))
            } else {
                let warn = s.phase == .riding && left <= countdownWarnSeconds && !x.stale
                m.top.append(Segment([Run("Interval ", .label), Run(Format.clock(left), warn ? .yellow : num), Run(" \(i.index + 1)/\(i.count)", .label)]))
            }
        }
        if let t = s.target {
            let hi: Tone = newInterval && !x.stale ? .green : num
            if t.kind == .erg {
                m.top.append(Segment([Run("Target ERG ", .label), Run(Format.watts(t.watts), hi), Run(" W", .label)]))
            } else {
                var runs = [Run("Target RPE ", .label), Run(t.rpe.map(Format.rpe) ?? "–", hi), Run(" ~\(Format.watts(t.watts)) W", .label)]
                let d = Format.rpeDescription(t.rpeDescription)
                if !d.isEmpty { runs += [Run(" · ", .label), Run(d, .label, scrolls: true)] }
                m.top.append(Segment(runs))
            }
        }
        m.top.append(Segment([Run("Gear ", .label), Run("\(s.gear)", num)]))
        m.top.append(Segment([Run(Format.watts(s.power), num), Run(" W", .label)]))
        m.top.append(Segment([Run("\(Int(s.cadence.rounded()))", num), Run(" rpm", .label)]))
        m.top.append(Segment([Run(s.hr.map { "\(Int($0.rounded()))" } ?? "—", num), Run(" bpm", .label)]))
        m.top.append(Segment([Run(Format.rideTime(s.ride.clockSec), num), Run(" / \(Format.rideTime(s.ride.totalSec))", .label)]))

        // --- Second line: the next interval, during the last 1:30 ---
        if lastStretch {
            if let n = s.next {
                var line: [Segment] = []
                if n.isSprint && left <= sprintSoonSeconds && s.phase != .paused {
                    line.append(Segment([Run("SPRINT IN \(left)s", .pink)]))
                } else {
                    line.append(Segment([Run("NEXT", .label)]))
                }
                var what = [Run(Format.clock(n.durationSec), num)]
                if n.kind == .erg {
                    what += [Run(" ERG ", .label), Run(Format.watts(n.watts), num), Run(" W", .label)]
                } else {
                    if let r = n.rpe { what += [Run(" RPE ", .label), Run(Format.rpe(r), num)] }
                    what.append(Run(" ~\(Format.watts(n.watts)) W", .label))
                }
                line.append(Segment(what))
                if !n.description.isEmpty { line.append(Segment([Run(n.description, .label, scrolls: true)])) }
                m.second = line
            } else {
                m.second = [Segment([Run("LAST", .label)]), Segment([Run("finish strong", .label)])]
            }
        }

        // --- Buttons: on hover, plus the exceptions that always show ---
        var showButtons = x.hovering
        switch s.phase {
        case .paused, .planDone: showButtons = true
        default: break
        }
        if x.endQuestionOpen { showButtons = true }
        if showButtons {
            if s.rpeRiseAvailable && moving { m.rButton = tick ? .rpeRiseDone : .rpeRise }
            if x.endQuestionOpen && moving {
                m.question = "End the ride?"
                m.buttons = [.endYes, .endNo]
            } else {
                switch s.phase {
                case .riding, .stopped: m.buttons = [.pause, .endAsk]
                case .paused: m.buttons = [.resume, .endAsk]
                case .planDone: m.buttons = [.keepRiding, .endNow]
                case .ready, .endQuestion, .finished: m.buttons = []
                }
            }
        } else if tick && s.rpeRiseAvailable && moving {
            m.rButton = .rpeRiseDone   // the tick shows even without the mouse, so you see it worked
        }

        // --- Faint or solid ---
        let attention: Bool
        switch s.phase {
        case .riding: attention = false
        case .stopped, .paused, .endQuestion, .planDone, .finished, .ready: attention = true
        }
        m.solid = attention || lastStretch || newInterval || tick || showButtons || lost.trainer || lost.hr || x.stale
        m.greenBorder = newInterval && !x.stale
        let hardNext = s.next.map { $0.isHard ?? $0.isSprint } ?? false
        m.pinkBorder = hardNext && lastStretch && left <= hardSoonSeconds && !m.greenBorder && !x.stale
        if x.stale { m.note = "SprintShift not responding" }
        return m
    }

    static func stateRun(_ p: RideState.Phase) -> Run {
        switch p {
        case .ready: return Run("READY", .label)
        case .riding: return Run("RIDING", .green)
        case .stopped: return Run("STOPPED", .yellow)
        case .paused: return Run("PAUSED", .yellow)
        case .endQuestion: return Run("ENDING", .yellow)
        case .planDone: return Run("PLAN DONE", .green)
        case .finished: return Run("FINISHED", .green)
        }
    }
}
