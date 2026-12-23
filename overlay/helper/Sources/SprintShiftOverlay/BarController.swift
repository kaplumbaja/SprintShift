import AppKit
import os
import SwiftUI
import OverlayRules

let overlayLog = Logger(subsystem: "local.sprintshift.overlay", category: "bar")

/// What the SwiftUI bar draws; the controller updates it.
@MainActor
final class BarHost: ObservableObject {
    @Published var model = BarModel()
    @Published var squareTop = false
    @Published var tabSide: BarWithTab.Side = .below
    @Published var minBarWidth: CGFloat = 0
    @Published var hoverSince: Date?
    var onButton: (BarButton) -> Void = { _ in }
    var onDrag: (_ ended: Bool) -> Void = { _ in }
}

struct BarRoot: View {
    @ObservedObject var host: BarHost

    var body: some View {
        BarWithTab(model: host.model, side: host.tabSide, squareTop: host.squareTop, minBarWidth: host.minBarWidth, scrollSince: host.hoverSince, onButton: host.onButton)
            // Drag anywhere but the buttons (they take their own clicks first)
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { _ in host.onDrag(false) }
                .onEnded { _ in host.onDrag(true) })
    }
}

/// The window's content: sees the mouse come and go (also while another app is active),
/// and takes the first click.
final class TrackingContainer: NSView {
    var onHover: (Bool) -> Void = { _ in }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the bar window: builds the model from the latest reading, sizes and places the window,
/// and shows or hides it.
@MainActor
final class BarController {
    private let host = BarHost()
    private let panel: BarPanel
    private let hosting: FirstClickHostingView<BarRoot>
    private var uiTimer: Timer?

    // Inputs
    private(set) var status: BridgeStatus = .chromeNotRunning
    private var stale = false
    private var readAt = Date()
    private var memory = RideMemory()
    private var hover = HoverState()
    private(set) var endQuestionOpen = false
    var hiddenByUser = false { didSet { refresh() } }
    /// A ride was running at the last good reading: the ⌃⌥ shortcuts belong to the bar.
    private(set) var rideSeen = false { didSet { if rideSeen != oldValue { onChange() } } }
    let demo: Bool

    // Placement
    private var book: PlacementBook
    private var zone: SnapZone = .top
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private static let bookKey = "placements"

    /// Commands for SprintShift (through the bridge, or the demo ride).
    var send: (String) -> Void = { _ in }
    /// Called when the bar shows or hides, or a ride starts or ends (for the shortcuts).
    var onChange: () -> Void = {}

    init(demo: Bool) {
        self.demo = demo
        if let data = UserDefaults.standard.data(forKey: Self.bookKey), let b = try? JSONDecoder().decode(PlacementBook.self, from: data) {
            book = b
        } else {
            book = PlacementBook()
        }
        hosting = FirstClickHostingView(rootView: BarRoot(host: host))
        let container = TrackingContainer()
        container.addSubview(hosting)
        panel = BarPanel(contentView: container)
        container.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        host.onButton = { [weak self] b in self?.pressed(b) }
        host.onDrag = { [weak self] ended in self?.dragged(ended: ended) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeOnScreen() }
        }
    }

    // MARK: - Readings

    func update(_ newStatus: BridgeStatus, stale isStale: Bool) {
        logStatus(newStatus, stale: isStale)
        stale = isStale
        if !isStale {
            status = newStatus
            readAt = Date()
            if let s = newStatus.state {
                memory.observe(s, now: readAt)
                if s.hasRide {
                    rideSeen = true
                } else {
                    rideSeen = false
                    hiddenByUser = false           // the next ride shows the bar again
                    host.minBarWidth = 0           // and starts at its own width
                }
                if endQuestionOpen && !(s.phase == .riding || s.phase == .stopped || s.phase == .paused) { endQuestionOpen = false }
            } else if newStatus == .chromeNotRunning || newStatus == .noTab {
                rideSeen = false
            }
        }
        refresh()
    }

    private var lastLogged = ""
    /// Writes the status to the system log when it changes (read with `log show`/`log stream`).
    private func logStatus(_ s: BridgeStatus, stale: Bool) {
        var text = stale ? "not responding" : s.message
        if let st = s.state { text += " · phase \(st.phase.rawValue)" + (st.rideView == true ? " · ride view" : "") }
        guard text != lastLogged else { return }
        lastLogged = text
        overlayLog.notice("status: \(text, privacy: .public)")
    }

    var currentState: RideState? { status.state }

    // MARK: - Drawing

    private var chromeInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ChromeBridge.chromeBundleID
    }

    private var frontAppID: String { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none" }
    private var lastSpaceFix = Date.distantPast
    private var spaceFixFailed = false   // logged once, until it works again

    var isShowing: Bool { panel.isVisible }

    func refresh() {
        let now = Date()
        // A cut description scrolls from the moment the mouse comes onto the bar
        let hovering = hover.active(at: now)
        if hovering && host.hoverSince == nil { host.hoverSince = now }
        if !hovering && host.hoverSince != nil { host.hoverSince = nil }
        let show = BarVisibility.shows(VisibilityInputs(status: status, chromeInFront: chromeInFront,
                                                        hiddenByUser: hiddenByUser, rideSeen: rideSeen, demo: demo))
        let model: BarModel
        if let s = status.state {
            model = DisplayRules.model(BarInputs(state: s, readAt: readAt, now: now, stale: stale,
                                                 hovering: hover.active(at: now), endQuestionOpen: endQuestionOpen), memory: &memory)
        } else {
            model = .message(status.message)
        }
        if host.model != model { host.model = model }
        host.squareTop = Snapping.squareTopCorners(zone)
        // The buttons' tab faces into the screen: below the bar in the top half, above it in the bottom half
        let side: BarWithTab.Side = panelInTopHalf ? .below : .above
        if host.tabSide != side { host.tabSide = side }
        if show {
            fitToContent()
            if !panel.isVisible {
                placeOnScreen()
                panel.orderFrontRegardless()
                overlayLog.notice("bar shown at \(NSStringFromRect(self.panel.frame), privacy: .public), visible \(self.panel.isVisible), on active space \(self.panel.isOnActiveSpace), front app \(self.frontAppID, privacy: .public)")
                onChange()
            } else if !panel.isOnActiveSpace, Date().timeIntervalSince(lastSpaceFix) > 1 {
                // Shown, but left behind on another Space (a Space switch while it was ordered in):
                // order it out and in again, so it joins the Space in front
                lastSpaceFix = Date()
                panel.orderOut(nil)
                panel.orderFrontRegardless()
                let fixed = panel.isOnActiveSpace
                if fixed || !spaceFixFailed {
                    overlayLog.notice("bar was not on the active space: shown again, on active space now \(fixed), front app \(self.frontAppID, privacy: .public)")
                }
                spaceFixFailed = !fixed
            }
        } else if panel.isVisible {
            overlayLog.notice("bar hidden (Chrome in front: \(self.chromeInFront), SprintShift visible: \(self.status.state?.pageVisible ?? true), hidden by user: \(self.hiddenByUser))")
            panel.orderOut(nil)
            hover = HoverState()
            onChange()
        }
        tick(while: panel.isVisible)
    }

    /// Ticks the countdown between readings and ends the hover linger and the R tick,
    /// only while the bar is on screen.
    private func tick(while showing: Bool) {
        if showing, uiTimer == nil {
            uiTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        } else if !showing, let t = uiTimer {
            t.invalidate()
            uiTimer = nil
        }
    }

    private var panelInTopHalf: Bool {
        guard let (screen, _) = screenAndID() else { return true }
        return panel.frame.midY > screen.frame.midY
    }

    // MARK: - Hover and buttons

    private func hoverChanged(_ inside: Bool) {
        if inside { hover.enter() } else { hover.leave(at: Date()) }
        refresh()
    }

    private func pressed(_ b: BarButton) {
        switch b {
        case .endAsk: endQuestionOpen = true
        case .endNo: endQuestionOpen = false
        default:
            if b == .endYes { endQuestionOpen = false }
            if let cmd = b.command { send(cmd) }
        }
        refresh()
    }

    /// From the shortcuts and the menu.
    func command(_ cmd: String) { send(cmd) }

    // MARK: - Placement

    private func screenAndID() -> (NSScreen, String)? {
        let screens = NSScreen.screens
        guard let main = screens.first else { return nil }
        let ids = screens.map(Self.displayID)
        let chosen = book.display(connected: ids, main: Self.displayID(main))
        let screen = screens.first { Self.displayID($0) == chosen } ?? main
        return (screen, Self.displayID(screen))
    }

    static func displayID(_ screen: NSScreen) -> String {
        guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID(n.uint32Value))?.takeRetainedValue() else { return "main" }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private var contentSize: CGSize {
        let s = hosting.fittingSize
        return CGSize(width: ceil(s.width), height: ceil(s.height))
    }

    /// Puts the bar where it was saved on the bar's display.
    func placeOnScreen() {
        guard let (screen, id) = screenAndID() else { return }
        let mainID = NSScreen.screens.first.map(Self.displayID) ?? id
        let (frame, z) = PlacementBook.frame(size: contentSize, placement: book.placement(for: id, main: mainID), screen: screen.frame)
        zone = z
        setFrame(frame)
    }

    /// The content changed size: grow away from the nearest screen edges, from the saved place,
    /// so the bar comes back to the same spot after it was hidden.
    private func fitToContent() {
        // The bar keeps the widest it has been this ride: changing text never makes it narrower again
        if contentSize.width > host.minBarWidth { host.minBarWidth = contentSize.width }
        let size = contentSize
        guard size != panel.frame.size, let (screen, _) = screenAndID() else { return }
        if dragStart == nil { placeOnScreen() } else { setFrame(Snapping.resized(panel.frame, to: size, zone: zone, on: screen.frame)) }
    }

    private func setFrame(_ f: CGRect) {
        panel.setFrame(f, display: true)
        hosting.frame = CGRect(origin: .zero, size: f.size)
    }

    private func dragged(ended: Bool) {
        let mouse = NSEvent.mouseLocation
        if dragStart == nil { dragStart = (mouse, panel.frame.origin) }
        guard let start = dragStart else { return }
        var f = panel.frame
        f.origin = NSPoint(x: start.origin.x + mouse.x - start.mouse.x, y: start.origin.y + mouse.y - start.mouse.y)
        guard ended else { panel.setFrameOrigin(f.origin); return }
        dragStart = nil
        // Dropped: snap on the screen it is on, and remember it there
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: f.midX, y: f.midY)) } ?? NSScreen.screens.first
        guard let screen else { return }
        zone = Snapping.zone(for: f, on: screen.frame)
        let snapped = Snapping.snapped(f, to: zone, on: screen.frame)
        setFrame(snapped)
        let id = Self.displayID(screen)
        book.chosenDisplay = id
        book.save(snapped, zone: zone, display: id, screen: screen.frame)
        saveBook()
        refresh()
    }

    func resetPosition() {
        if let (_, id) = screenAndID() { book.reset(display: id); saveBook() }
        placeOnScreen()
    }

    /// The displays to choose from (name, id, chosen).
    var displays: [(name: String, id: String, chosen: Bool)] {
        let current = screenAndID()?.1
        return NSScreen.screens.map { ($0.localizedName, Self.displayID($0), Self.displayID($0) == current) }
    }

    func choose(display id: String) {
        book.chosenDisplay = id
        saveBook()
        placeOnScreen()
    }

    private func saveBook() {
        if let data = try? JSONEncoder().encode(book) { UserDefaults.standard.set(data, forKey: Self.bookKey) }
    }
}
