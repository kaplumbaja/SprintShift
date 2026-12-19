import Foundation

public enum Format {
    /// Interval timer: "18:40", "01:12", "1:05:00".
    public static func clock(_ sec: Int) -> String {
        let s = max(0, sec)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// Ride time: "41:20", "1:30:00", "5:07".
    public static func rideTime(_ sec: Int) -> String {
        let s = max(0, sec)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "3-4" → "3–4".
    public static func rpe(_ rpe: String) -> String {
        rpe.replacingOccurrences(of: "-", with: "–")
    }

    /// The app's RPE wording. A range comes as one line per end ("3: Moderate · full sentences");
    /// it becomes the two feels, "Moderate → Somewhat hard".
    public static func rpeDescription(_ text: String) -> String {
        let lines = text.split(separator: "\n").map(String.init)
        guard lines.count > 1 else { return text }
        return lines.map { line -> String in
            var feel = line
            if let colon = feel.range(of: ": ") { feel = String(feel[colon.upperBound...]) }
            if let dot = feel.range(of: " · ") { feel = String(feel[..<dot.lowerBound]) }
            return feel
        }.joined(separator: " → ")
    }

    public static func watts(_ w: Double) -> String { String(Int(w.rounded())) }
}
