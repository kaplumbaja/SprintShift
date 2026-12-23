import Foundation

/// SprintShift's `SprintShiftOverlay.state()`, version 1.
public struct RideState: Decodable, Sendable, Equatable {
    public static let knownVersion = 1

    public enum Phase: String, Decodable, Sendable {
        case ready, riding, paused, stopped, endQuestion, planDone, finished
    }

    public struct Interval: Decodable, Sendable, Equatable {
        public var index: Int
        public var count: Int
        public var timeLeftSec: Int
        public var elapsedSec: Int
        public var isFree: Bool
    }

    public enum Kind: String, Decodable, Sendable {
        case rpe, erg
    }

    public struct Target: Decodable, Sendable, Equatable {
        public var kind: Kind
        public var rpe: String?
        public var rpeDescription: String
        public var watts: Double
    }

    public struct Ride: Decodable, Sendable, Equatable {
        public var clockSec: Int
        public var totalSec: Int
    }

    public struct Next: Decodable, Sendable, Equatable {
        public var durationSec: Int
        public var kind: Kind
        public var rpe: String?
        public var watts: Double
        public var description: String
        public var isSprint: Bool
        /// Harder than zone 2, sprints included (missing from older pages)
        public var isHard: Bool?
    }

    public struct Devices: Decodable, Sendable, Equatable {
        public var trainer: Bool
        public var click: Bool
        public var hr: Bool
    }

    public var version: Int
    public var phase: Phase
    public var interval: Interval?
    public var target: Target?
    public var gear: Int
    public var power: Double
    public var cadence: Double
    public var hr: Double?
    public var ride: Ride
    public var next: Next?
    public var rpeRiseAvailable: Bool
    public var rpeRiseLoggedAt: Int?
    public var devices: Devices
    /// SprintShift's ride view is open (missing from older pages)
    public var rideView: Bool?
    /// The page can be seen: its tab is in front and its window is neither covered nor on another Space
    /// (added by the bridge; missing when unknown)
    public var pageVisible: Bool?

    /// A ride exists, or is about to: the bar has something to show.
    public var hasRide: Bool {
        switch phase {
        case .riding, .paused, .stopped, .endQuestion, .planDone: return true
        case .ready: return rideView == true   // in the ride view, waiting for Start
        case .finished: return false
        }
    }
}

public enum HookReading: Sendable, Equatable {
    case state(RideState)
    case hookMissing
    case hookTooNew(Int)
    case unreadable

    /// Decodes what the page answered: the state's JSON, or "nohook".
    public static func decode(_ answer: String) -> HookReading {
        if answer == "nohook" { return .hookMissing }
        guard let data = answer.data(using: .utf8) else { return .unreadable }
        struct VersionOnly: Decodable { var version: Int }
        guard let v = try? JSONDecoder().decode(VersionOnly.self, from: data) else { return .unreadable }
        if v.version > RideState.knownVersion { return .hookTooNew(v.version) }
        guard let s = try? JSONDecoder().decode(RideState.self, from: data) else { return .unreadable }
        return .state(s)
    }
}
