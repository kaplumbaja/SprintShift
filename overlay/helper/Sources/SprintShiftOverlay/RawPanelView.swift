import SwiftUI
import OverlayRules

/// What the plain panel shows. Replaced by the real bar later.
@MainActor
final class PanelModel: ObservableObject {
    @Published var status: BridgeStatus = .chromeNotRunning
    @Published var stale = false
    var send: (String) -> Void = { _ in }
}

/// Unstyled: the raw numbers from `state()`, and plain buttons to send commands.
struct RawPanelView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch model.status {
            case .connected(let s):
                Text(line1(s)).font(.system(size: 14, weight: .semibold, design: .monospaced))
                Text(line2(s)).font(.system(size: 12, design: .monospaced))
                if model.stale { Text("SprintShift not responding").foregroundStyle(.yellow) }
                HStack {
                    ForEach(["pauseToggle", "rpeRise", "gearDown", "gearUp", "sprintToggle", "keepRiding", "end"], id: \.self) { cmd in
                        Button(cmd) { model.send(cmd) }
                    }
                }
            default:
                Text(model.status.message).font(.system(size: 14, weight: .semibold))
            }
        }
        .padding(12)
        .frame(minWidth: 600, alignment: .leading)
        .foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.85)))
    }

    private func mmss(_ sec: Int) -> String { String(format: "%d:%02d", sec / 60, sec % 60) }

    private func line1(_ s: RideState) -> String {
        var parts = ["\(s.phase.rawValue)"]
        if let i = s.interval { parts.append("int \(mmss(i.timeLeftSec)) \(i.index + 1)/\(i.count)\(i.isFree ? " free" : "")") }
        if let t = s.target {
            parts.append(t.kind == .erg ? "ERG \(Int(t.watts)) W" : "RPE \(t.rpe ?? "–") ~\(Int(t.watts)) W")
        }
        parts.append("gear \(s.gear)")
        parts.append("\(Int(s.power)) W")
        parts.append("\(Int(s.cadence)) rpm")
        parts.append(s.hr.map { "\(Int($0)) bpm" } ?? "– bpm")
        parts.append("\(mmss(s.ride.clockSec)) / \(mmss(s.ride.totalSec))")
        return parts.joined(separator: " · ")
    }

    private func line2(_ s: RideState) -> String {
        var parts: [String] = []
        if let n = s.next {
            parts.append("next \(mmss(n.durationSec)) \(n.kind == .erg ? "ERG" : "RPE \(n.rpe ?? "–")") ~\(Int(n.watts)) W\(n.isSprint ? " SPRINT" : "") \(n.description)")
        } else {
            parts.append("last interval")
        }
        if let d = s.target?.rpeDescription, !d.isEmpty { parts.append(d.replacingOccurrences(of: "\n", with: " → ")) }
        parts.append("R \(s.rpeRiseAvailable ? "yes" : "no")\(s.rpeRiseLoggedAt.map { " @\($0)" } ?? "")")
        parts.append("trainer \(s.devices.trainer ? "on" : "off") click \(s.devices.click ? "on" : "off") hr \(s.devices.hr ? "on" : "off")")
        return parts.joined(separator: " · ")
    }
}
