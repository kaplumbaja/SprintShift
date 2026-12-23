import CoreGraphics
import Foundation
import Testing
@testable import OverlayRules

@Suite struct VisibilityTests {
    func shows(_ status: BridgeStatus, front: Bool = false, hidden: Bool = false, seen: Bool = false, demo: Bool = false) -> Bool {
        BarVisibility.shows(VisibilityInputs(status: status, chromeInFront: front, hiddenByUser: hidden, rideSeen: seen, demo: demo))
    }

    @Test func showsDuringARideWhenChromeIsNotInFront() {
        #expect(shows(.connected(ride())))
        #expect(shows(.connected(ride(phase: .paused))))
        #expect(shows(.connected(ride(phase: .planDone))))
        #expect(!shows(.connected(ride()), front: true))
        #expect(!shows(.connected(ride()), hidden: true))
    }

    @Test func chromeInFrontHidesTheBarOnlyWhileSprintShiftIsVisible() {
        var s = ride()
        s.pageVisible = false                          // another tab, or SprintShift on another Space
        #expect(shows(.connected(s), front: true))
        #expect(!shows(.connected(s), front: true, hidden: true))
        s.pageVisible = true
        #expect(!shows(.connected(s), front: true))
        #expect(shows(.connected(s)))                  // visible beside another app in front
    }

    @Test func hiddenWithoutARide() {
        #expect(!shows(.connected(ride(phase: .ready))))
        #expect(!shows(.connected(ride(phase: .finished))))
        #expect(!shows(.chromeNotRunning, seen: true))
        #expect(!shows(.noTab, seen: true))
    }

    @Test func setupProblems() {
        #expect(shows(.javaScriptOff))                 // say it even before the first ride
        #expect(shows(.hookTooNew(2)))
        #expect(!shows(.javaScriptOff, front: true))
        #expect(!shows(.hookMissing))                  // an old SprintShift tab, no ride: menu only
        #expect(shows(.hookMissing, seen: true))       // reloaded an old copy mid-ride: say so
        #expect(!shows(.notPermitted))
        #expect(shows(.notPermitted, seen: true))
    }

    @Test func demoAlwaysShowsUnlessHidden() {
        #expect(shows(.connected(ride(phase: .ready)), front: true, demo: true))
        #expect(!shows(.connected(ride()), hidden: true, demo: true))
    }
}

@Suite struct BridgeErrorTests {
    @Test func sortsChromesErrors() {
        #expect(BridgeStatus.fromScriptError(number: -1743, message: "Not authorized to send Apple events to Google Chrome.") == .notPermitted)
        #expect(BridgeStatus.fromScriptError(number: 12, message: "Google Chrome got an error: Executing JavaScript through AppleScript is turned off. To turn it on, from the menu bar, go to View > Developer > Allow JavaScript from Apple Events.") == .javaScriptOff)
        #expect(BridgeStatus.fromScriptError(number: -600, message: "Application isn’t running.") == .chromeNotRunning)
        #expect(BridgeStatus.fromScriptError(number: -1728, message: "Can’t get tab id 5 of window id 2.") == nil)
        #expect(BridgeStatus.fromScriptError(number: -1712, message: "AppleEvent timed out.") == .failed("not answering"))
        #expect(BridgeStatus.fromScriptError(number: -2700, message: "Something else") == .failed("Something else"))
    }

    @Test func messages() {
        #expect(BridgeStatus.hookMissing.message == "Reload SprintShift")
        #expect(BridgeStatus.hookTooNew(2).message == "Update SprintShift Overlay")
        #expect(BridgeStatus.connected(ride()).state != nil && BridgeStatus.noTab.state == nil)
    }
}

@Suite struct PlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)
    let second = CGRect(x: 1710, y: 0, width: 2560, height: 1440)
    let size = CGSize(width: 1090, height: 48)

    @Test func nothingSavedMeansTheMiddleOfTheTopEdge() {
        let (f, zone) = PlacementBook.frame(size: size, placement: nil, screen: screen)
        #expect(zone == .top)
        #expect(f == CGRect(x: 310, y: 1059, width: 1090, height: 48))
    }

    @Test func savedPerDisplayRelativeToTheScreen() {
        var book = PlacementBook()
        book.save(CGRect(x: 1710 + 100, y: 200, width: 1090, height: 48), zone: .free, display: "ext", screen: second)
        let p = book.placement(for: "ext", main: "main")
        #expect(p == SavedPlacement(zone: .free, x: 100, y: 200, width: 1090, height: 48))
        #expect(PlacementBook.frame(size: size, placement: p, screen: second).0.origin == CGPoint(x: 1810, y: 200))
    }

    @Test func aMissingDisplayFallsBackToTheMainOne() {
        var book = PlacementBook()
        book.save(CGRect(x: 0, y: 1059, width: 1090, height: 48), zone: .topLeft, display: "main", screen: screen)
        #expect(book.placement(for: "gone", main: "main")?.zone == .topLeft)
        book.reset(display: "main")
        #expect(book.placement(for: "main", main: "main") == nil)
    }

    @Test func aSnapZoneFollowsTheBarsNewSize() {
        // saved at the top right with no buttons; drawn wider later, it stays in the corner
        let p = SavedPlacement(zone: .topRight, x: 620, y: 1059)
        let (f, _) = PlacementBook.frame(size: CGSize(width: 1310, height: 48), placement: p, screen: screen)
        #expect(f.maxX == 1710 && f.maxY == 1107)
    }

    @Test func theSameSizeAlwaysComesBackToTheSamePlace() {
        // placed right of the middle, then wider during the ride: grows left, and is there again after hiding
        var book = PlacementBook()
        book.save(CGRect(x: 478, y: 140, width: 842, height: 80), zone: .bottom, display: "main", screen: screen)
        let p = book.placement(for: "main", main: "main")
        let wide = CGSize(width: 1158, height: 80)
        #expect(PlacementBook.frame(size: wide, placement: p, screen: screen).0 == CGRect(x: 162, y: 140, width: 1158, height: 80))
        #expect(PlacementBook.frame(size: CGSize(width: 842, height: 80), placement: p, screen: screen).0.minX == 478)
    }

    @Test func readsAPlaceSavedWithoutASize() throws {
        let p = try JSONDecoder().decode(SavedPlacement.self, from: Data(#"{"zone":"free","x":100,"y":200}"#.utf8))
        #expect(PlacementBook.frame(size: size, placement: p, screen: screen).0.origin == CGPoint(x: 100, y: 200))
    }

    @Test func chosenDisplay() {
        var book = PlacementBook()
        #expect(book.display(connected: ["main", "ext"], main: "main") == "main")
        book.chosenDisplay = "ext"
        #expect(book.display(connected: ["main", "ext"], main: "main") == "ext")
        #expect(book.display(connected: ["main"], main: "main") == "main")   // unplugged
    }

    @Test func roundTripsThroughJSON() throws {
        var book = PlacementBook()
        book.chosenDisplay = "ext"
        book.save(CGRect(x: 5, y: 140, width: 10, height: 10), zone: .bottom, display: "main", screen: screen)
        let data = try JSONEncoder().encode(book)
        #expect(try JSONDecoder().decode(PlacementBook.self, from: data) == book)
    }
}
