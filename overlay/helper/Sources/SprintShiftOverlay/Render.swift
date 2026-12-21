import AppKit
import SwiftUI
import OverlayRules

/// `--render <folder>`: saves a picture of every bar state, over a bright "video", to compare
/// with the mockups. No Chrome and no window needed.
@MainActor
enum Render {
    struct Shot { var name: String; var title: String; var model: BarModel; var squareTop = false; var scrolledFor: Double? = nil }

    static func shots() -> [Shot] {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func model(_ s: RideState, hovering: Bool = false, ask: Bool = false, stale: Bool = false, memory: RideMemory? = nil) -> BarModel {
            var mem = memory ?? { var m = RideMemory(); m.observe(s, now: t0); return m }()
            return DisplayRules.model(BarInputs(state: s, readAt: t0, now: t0, stale: stale, hovering: hovering, endQuestionOpen: ask), memory: &mem)
        }
        let riding = DemoRide.state(at: 40)            // 1:20 into the first 2:00 interval
        let early = DemoRide.state(at: 20)
        var shots: [Shot] = [
            Shot(name: "01-faint", title: "Riding, faint, mouse elsewhere (LIT)", model: model(early)),
            Shot(name: "02-hover", title: "Mouse on the bar: R, Pause, End", model: model(early, hovering: true)),
            Shot(name: "03-last-90", title: "Last 1:30: two lines, solid", model: model(riding)),
            Shot(name: "03b-long-next", title: "Last 1:30, long next description: cut short", model: {
                var s = riding
                s.next?.description = "progressive build from Zone 3 to Zone 5, stay seated, cadence 95-105, then hold the last minute at threshold with smooth breathing"
                return model(s)
            }()),
            Shot(name: "03c-long-next-scrolling", title: "Mouse on the bar: the long description scrolls (3 s in)", model: {
                var s = riding
                s.next?.description = "progressive build from Zone 3 to Zone 5, stay seated, cadence 95-105, then hold the last minute at threshold with smooth breathing"
                return model(s, hovering: true)
            }(), scrolledFor: 3),
            Shot(name: "04-range", title: "RPE range, new interval (green, first 5 s)", model: model(DemoRide.state(at: 122))),
            Shot(name: "04b-range-scrolling", title: "RPE range, mouse on the bar: both descriptions scroll (3 s in)", model: model(DemoRide.state(at: 122), hovering: true), scrolledFor: 3),
            Shot(name: "05-sprint-in", title: "Sprint next: SPRINT IN, countdown yellow", model: model(DemoRide.state(at: 146))),
            Shot(name: "05b-hard-soon", title: "Hard interval in 12 s: pink border", model: model(DemoRide.state(at: 328))),
            Shot(name: "06-erg", title: "ERG interval", model: model(DemoRide.state(at: 260))),
            Shot(name: "07-last", title: "Last interval", model: model(DemoRide.state(at: 400))),
            Shot(name: "08-paused", title: "Paused: Resume and End always shown", model: model(DemoRide.state(at: 20, phase: .paused))),
            Shot(name: "09-end-question", title: "End pressed: End the ride? Yes / No", model: model(early, ask: true)),
            Shot(name: "10-plan-done", title: "Plan done: Keep riding / End", model: model(DemoRide.state(at: 429, phase: .planDone))),
            Shot(name: "11-hiit-no-r", title: "HIIT / SIT: no R", model: model(DemoRide.state(at: 20, rpeRise: false), hovering: true)),
            Shot(name: "13-hr-lost", title: "HR lost", model: {
                var m = RideMemory(); m.observe(early, now: t0)
                let lost = DemoRide.state(at: 20, hrConnected: false)
                m.observe(lost, now: t0)
                return model(lost, memory: m)
            }()),
            Shot(name: "14-not-responding", title: "SprintShift not responding", model: model(early, stale: true)),
            Shot(name: "15-message", title: "A setup problem", model: .message("Turn on Chrome → View → Developer → Allow JavaScript from Apple Events")),
            Shot(name: "16-top-edge", title: "Snapped to the top edge: square top corners", model: model(early), squareTop: true)
        ]
        var tick = RideMemory()
        tick.observe(DemoRide.state(at: 20), now: t0)
        tick.observe(DemoRide.state(at: 21, riseAt: 2500), now: t0)
        shots.insert(Shot(name: "12-r-tick", title: "R pressed: R ✓ for 3 s, solid", model: model(DemoRide.state(at: 21, riseAt: 2500), memory: tick)), at: 11)
        return shots
    }

    static func run(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        print("Font: \(Fonts.interLoaded ? "Inter (bundled)" : "system font (Inter not found)")")
        for shot in shots() {
            let view = VStack(alignment: .leading, spacing: 14) {
                Text(shot.title).font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                BarWithTab(model: shot.model, side: .below, squareTop: shot.squareTop, scrollSince: shot.scrolledFor.map { Date().addingTimeInterval(-$0) })
            }
            .padding(28)
            .background(LinearGradient(colors: [.white, Color(red: 0.91, green: 0.93, blue: 0.97), Color(red: 1, green: 0.97, blue: 0.9)],
                                       startPoint: .leading, endPoint: .trailing))
            let r = ImageRenderer(content: view)
            r.scale = 2
            guard let image = r.cgImage else { print("could not render \(shot.name)"); continue }
            let rep = NSBitmapImageRep(cgImage: image)
            let url = folder.appendingPathComponent("\(shot.name).png")
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print("\(url.path)  \(Int(CGFloat(image.width) / 2 - 56)) pt wide")
        }
    }
}
