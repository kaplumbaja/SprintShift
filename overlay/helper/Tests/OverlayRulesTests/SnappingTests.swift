import CoreGraphics
import Testing
@testable import OverlayRules

@Suite struct SnappingTests {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)   // 15-inch MacBook Air
    let size = CGSize(width: 1090, height: 40)

    func frame(x: CGFloat, y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }

    @Test func zones() {
        #expect(Snapping.zone(for: frame(x: 300, y: 1107 - 40 - 20), on: screen) == .top)
        #expect(Snapping.zone(for: frame(x: 300, y: 1107 - 40 - 30), on: screen) == .free)
        #expect(Snapping.zone(for: frame(x: 10, y: 1107 - 40), on: screen) == .topLeft)
        #expect(Snapping.zone(for: frame(x: 1710 - 1090 - 15, y: 1107 - 40 - 5), on: screen) == .topRight)
        #expect(Snapping.zone(for: frame(x: 300, y: Snapping.bottomInset + 20), on: screen) == .bottom)
        #expect(Snapping.zone(for: frame(x: 300, y: 500), on: screen) == .free)
    }

    @Test func snappedFrames() {
        #expect(Snapping.snapped(frame(x: 300, y: 1050), to: .top, on: screen) == frame(x: 300, y: 1067))
        #expect(Snapping.snapped(frame(x: 10, y: 1050), to: .topLeft, on: screen) == frame(x: 0, y: 1067))
        #expect(Snapping.snapped(frame(x: 600, y: 1050), to: .topRight, on: screen) == frame(x: 620, y: 1067))
        #expect(Snapping.snapped(frame(x: 300, y: 150), to: .bottom, on: screen) == frame(x: 300, y: Snapping.bottomInset))
        #expect(Snapping.snapped(frame(x: 900, y: -20), to: .free, on: screen) == frame(x: 620, y: 0))   // kept on screen
        #expect(Snapping.squareTopCorners(.top) && Snapping.squareTopCorners(.topRight) && !Snapping.squareTopCorners(.bottom))
    }

    @Test func growsAwayFromTheNearestEdges() {
        let wider = CGSize(width: 1310, height: 40)
        // left half, top: the left edge stays, grows right
        #expect(Snapping.resized(frame(x: 100, y: 1067), to: wider, zone: .top, on: screen).minX == 100)
        // top right corner: the right edge stays, grows left
        #expect(Snapping.resized(frame(x: 620, y: 1067), to: wider, zone: .topRight, on: screen).maxX == 1710)
        // second line at the top: the top edge stays, grows down
        let taller = CGSize(width: 1090, height: 72)
        #expect(Snapping.resized(frame(x: 100, y: 1067), to: taller, zone: .top, on: screen).maxY == 1107)
        // at the bottom: the bottom edge stays, grows up
        #expect(Snapping.resized(frame(x: 100, y: 140), to: taller, zone: .bottom, on: screen).minY == 140)
        // never off screen
        let r = Snapping.resized(frame(x: 500, y: 600), to: wider, zone: .free, on: screen)
        #expect(r.maxX <= 1710 && r.minX >= 0)
    }
}
