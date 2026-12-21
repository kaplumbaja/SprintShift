import Foundation

/// A short made-up workout, for looking at the bar without Chrome (`--demo`, `--render`).
public enum DemoRide {
    struct Block { var sec: Int; var erg: Bool; var rpe: String?; var watts: Double; var text: String; var sprint: Bool }

    static let blocks: [Block] = [
        Block(sec: 120, erg: false, rpe: "2", watts: 150, text: "easy spin, nasal breathing", sprint: false),
        Block(sec: 30, erg: false, rpe: "3-4", watts: 200, text: "steady, stay aerobic", sprint: false),
        Block(sec: 10, erg: false, rpe: "10", watts: 840, text: "all-out sprint", sprint: true),
        Block(sec: 60, erg: false, rpe: "2", watts: 150, text: "recover", sprint: false),
        Block(sec: 120, erg: true, rpe: nil, watts: 315, text: "at 105% FTP erg", sprint: false),
        Block(sec: 90, erg: false, rpe: "9", watts: 410, text: "VO2 effort", sprint: false)
    ]

    /// The app's own RPE wording (RPE_FEEL in sprintshift.html).
    static func feel(_ rpe: Double) -> String {
        let table: [(Double, String)] = [
            (1.5, "Very easy"), (2.5, "Easy · nasal breathing, free talking"), (3.25, "Moderate · full sentences"),
            (3.75, "Upper zone 2"), (4.5, "Somewhat hard · rhythmic breathing"), (5.5, "Hard · stronger breathing"),
            (7.5, "Harder to very hard · few words"), (9.5, "Super hard · 1–3 words, fast breathing")
        ]
        return table.first { rpe <= $0.0 }?.1 ?? "Maximal · all out"
    }

    static func description(_ rpe: String) -> String {
        let nums = rpe.split(separator: "-").compactMap { Double($0) }
        guard let lo = nums.first, let hi = nums.last else { return "" }
        if nums.count < 2 || feel(lo) == feel(hi) { return feel(hi) }
        return "\(rpe.split(separator: "-")[0]): \(feel(lo))\n\(rpe.split(separator: "-")[1]): \(feel(hi))"
    }

    public static var totalSec: Int { blocks.reduce(0) { $0 + $1.sec } }

    /// The ride `rideSec` seconds in (it loops), as the hook would report it.
    public static func state(at rideSec: Int, phase: RideState.Phase = .riding, rpeRise: Bool = true,
                             riseAt: Int? = nil, hrConnected: Bool = true) -> RideState {
        let t = rideSec % totalSec
        var start = 0
        var index = 0
        while index < blocks.count - 1 && t >= start + blocks[index].sec { start += blocks[index].sec; index += 1 }
        let b = blocks[index]
        let elapsed = t - start
        let next = index + 1 < blocks.count ? blocks[index + 1] : nil
        let wobble = Double((rideSec * 7) % 11) - 5
        return RideState(
            version: 1, phase: phase,
            interval: .init(index: index, count: blocks.count, timeLeftSec: b.sec - elapsed, elapsedSec: elapsed, isFree: false),
            target: .init(kind: b.erg ? .erg : .rpe, rpe: b.rpe, rpeDescription: b.rpe.map(description) ?? "", watts: b.watts),
            gear: b.sprint ? 34 : 8, power: b.watts + wobble, cadence: b.sprint ? 112 : 88, hr: 131,
            ride: .init(clockSec: 2480 + rideSec, totalSec: 5400),
            next: next.map { .init(durationSec: $0.sec, kind: $0.erg ? .erg : .rpe, rpe: $0.rpe, watts: $0.watts, description: $0.text, isSprint: $0.sprint, isHard: $0.sprint || $0.watts >= 228) },
            rpeRiseAvailable: rpeRise, rpeRiseLoggedAt: riseAt, devices: .init(trainer: true, click: true, hr: hrConnected))
    }
}
