import Foundation

/// Colour roles from chapter 1's readability table; the app maps them to real colours.
public enum Tone: Sendable, Equatable {
    case label      // #cbd5e1: labels, units, descriptions, NEXT
    case number     // #ffffff, weight 800
    case green      // #6ee7b7: RIDING, a new target
    case yellow     // #fcd34d: countdown in the last 10 s, PAUSED, warnings
    case pink       // #fecdd3: SPRINT IN
    case grey       // last values while SprintShift isn't answering
}

/// A piece of text in one tone.
public struct Run: Sendable, Equatable {
    public var text: String
    public var tone: Tone
    /// A description: cut to its room with "…", and scrolls while the mouse is on the bar
    public var scrolls = false
    public init(_ text: String, _ tone: Tone, scrolls: Bool = false) { self.text = text; self.tone = tone; self.scrolls = scrolls }
}

/// One item of a line (the bar draws a gap between items).
public struct Segment: Sendable, Equatable {
    public var runs: [Run]
    public init(_ runs: [Run]) { self.runs = runs }
    public var text: String { runs.map(\.text).joined() }
}

public enum BarButton: Sendable, Equatable {
    case rpeRise        // R
    case rpeRiseDone    // R ✓, green, for 3 s after a press
    case pause, resume
    case endAsk         // End: opens the bar's own "End the ride? Yes / No"
    case endYes, endNo
    case keepRiding     // Plan done
    case endNow         // Plan done: End goes straight to SprintShift's own question

    public var label: String {
        switch self {
        case .rpeRise: return "R"
        case .rpeRiseDone: return "R ✓"
        case .pause: return "Pause"
        case .resume: return "Resume"
        case .endAsk, .endNow: return "End"
        case .endYes: return "Yes"
        case .endNo: return "No"
        case .keepRiding: return "Keep riding"
        }
    }

    /// The hook command it sends, or nil for the bar's own Yes / No question.
    public var command: String? {
        switch self {
        case .rpeRise, .rpeRiseDone: return "rpeRise"
        case .pause, .resume: return "pauseToggle"
        case .endYes, .endNow: return "end"
        case .keepRiding: return "keepRiding"
        case .endAsk, .endNo: return nil
        }
    }
}

/// Everything the bar shows right now. Built only by `DisplayRules`.
public struct BarModel: Sendable, Equatable {
    /// Replaces the whole bar (a setup problem, or an old SprintShift).
    public var message: String?
    public var top: [Segment] = []
    /// The second line, or nil while only the top line shows.
    public var second: [Segment]?
    /// R or R ✓, after the ride time behind a divider; nil on HIIT / SIT rides or while hidden.
    public var rButton: BarButton?
    /// After the second divider: Pause / Resume, End, Keep riding, or Yes / No.
    public var buttons: [BarButton] = []
    /// "End the ride?" in front of Yes / No.
    public var question: String?
    /// Solid background (faint only makes the background see-through).
    public var solid = false
    /// Green border: the first 5 s of a new interval.
    public var greenBorder = false
    /// Pink border: the last 15 s before an interval harder than zone 2 (green wins).
    public var pinkBorder = false
    /// "SprintShift not responding" while the last values are greyed out.
    public var note: String?

    public init() {}

    public static func message(_ text: String) -> BarModel {
        var m = BarModel()
        m.message = text
        m.solid = true
        return m
    }
}
