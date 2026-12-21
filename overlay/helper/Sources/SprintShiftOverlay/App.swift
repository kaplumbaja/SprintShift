import AppKit
import ServiceManagement
import SwiftUI
import OverlayRules

@main
enum OverlayApp {
    @MainActor static func main() {
        Fonts.load()
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render"), i + 1 < args.count {
            Render.run(to: URL(fileURLWithPath: args[i + 1]))
            return
        }
        if args.contains("--check-shortcuts") {
            // Registers the shortcuts once, says which another app owns, and frees them again
            let keys = HotKeys()
            keys.register()
            for a in HotKeys.Action.allCases { print("\(keys.taken.contains(a) ? "TAKEN" : "ok   ")  \(a.title)") }
            keys.unregister()
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate(demo: args.contains("--demo"), raw: args.contains("--raw"))
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let demo: Bool
    private let raw: Bool
    private let bridge = ChromeBridge()
    private var poller: Poller?
    private var demoFeed: DemoFeed?
    private var bar: BarController?
    private let hotKeys = HotKeys()
    private var statusItem: NSStatusItem!

    // --raw: the plain panel from the first check
    private let rawModel = PanelModel()
    private var rawPanel: BarPanel?
    private var rawStatus: BridgeStatus = .chromeNotRunning

    init(demo: Bool, raw: Bool) {
        self.demo = demo
        self.raw = raw
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bicycle", accessibilityDescription: "SprintShift Overlay")
        let menu = NSMenu()
        menu.delegate = self   // rebuilt each time it opens, so it always shows the current state
        statusItem.menu = menu

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = Self.bundleID(note)
            MainActor.assumeIsolated { self?.appActivated(id) }
        }
        center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.frontAppChanged() }
        }
        center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard Self.bundleID(note) == ChromeBridge.chromeBundleID else { return }
            MainActor.assumeIsolated { self?.poller?.lookNow() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.poller?.lookNow() }
        }
        chromeWasInFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ChromeBridge.chromeBundleID

        if raw { startRaw(); return }

        let bar = BarController(demo: demo)
        self.bar = bar
        bar.onChange = { [weak self] in self?.updateHotKeys() }
        hotKeys.handler = { [weak self] action in self?.hotKey(action) }

        if demo {
            let feed = DemoFeed { [weak bar] status in bar?.update(status, stale: false) }
            demoFeed = feed
            bar.send = { [weak feed] cmd in feed?.run(cmd) }
            feed.start()
        } else {
            let poller = Poller(bridge: bridge) { [weak bar] status, stale in bar?.update(status, stale: stale) }
            self.poller = poller
            bar.send = { [weak self] cmd in
                self?.bridge.run(cmd) { [weak self] _ in self?.poller?.refreshSoon() }
            }
            poller.start()   // the first look at Chrome asks macOS for permission right away
        }
    }

    private nonisolated static func bundleID(_ note: Notification) -> String? {
        (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
    }

    private var chromeWasInFront = false

    /// Coming to Chrome or leaving it looks at the ride at once: it may have started there since the last look.
    private func appActivated(_ id: String?) {
        let chrome = id == ChromeBridge.chromeBundleID
        if chrome != chromeWasInFront { poller?.lookNow() }
        chromeWasInFront = chrome
        frontAppChanged()
    }

    private func frontAppChanged() {
        bar?.refresh()
        if raw { updateRawVisibility() }
    }

    // MARK: - Shortcuts

    /// Registered only while a ride exists, whichever app is in front.
    private func updateHotKeys() {
        guard let bar else { return }
        guard bar.rideSeen != hotKeys.isRegistered else { return }
        if bar.rideSeen { hotKeys.register() } else { hotKeys.unregister() }
        overlayLog.notice("shortcuts \(bar.rideSeen ? "on" : "off", privacy: .public)")
    }

    private func hotKey(_ action: HotKeys.Action) {
        guard let bar else { return }
        switch action {
        case .pause: bar.command("pauseToggle")
        case .toggleBar: bar.hiddenByUser.toggle()
        case .gearUp: bar.command("gearUp")
        case .gearDown: bar.command("gearDown")
        case .sprint: bar.command("sprintToggle")
        case .rpeRise: bar.command("rpeRise")
        case .openSprintShift: bridge.showSprintShift()
        }
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = raw ? rawStatus : (bar?.status ?? .chromeNotRunning)
        let line = NSMenuItem(title: demo ? "Demo ride (no Chrome)" : status.message, action: nil, keyEquivalent: "")
        line.isEnabled = false
        menu.addItem(line)
        menu.addItem(.separator())

        if let bar {
            let hidden = bar.hiddenByUser
            menu.addItem(item(hidden ? "Show bar" : "Hide bar", #selector(toggleBar), key: ""))
            menu.addItem(item("Reset position", #selector(resetPosition)))
            let displays = bar.displays
            if displays.count > 1 {
                let sub = NSMenu()
                for d in displays {
                    let i = item(d.name, #selector(chooseDisplay(_:)))
                    i.representedObject = d.id
                    i.state = d.chosen ? .on : .off
                    sub.addItem(i)
                }
                let screens = NSMenuItem(title: "Show the bar on", action: nil, keyEquivalent: "")
                screens.submenu = sub
                menu.addItem(screens)
            }
        }
        menu.addItem(item("Open SprintShift", #selector(openSprintShift)))
        menu.addItem(.separator())

        let shortcuts = NSMenu()
        for a in HotKeys.Action.allCases {
            let taken = hotKeys.taken.contains(a)
            let i = NSMenuItem(title: a.title + (taken ? " (taken by another app)" : ""), action: nil, keyEquivalent: "")
            i.isEnabled = false
            shortcuts.addItem(i)
        }
        let note = NSMenuItem(title: hotKeys.isRegistered ? "Active during this ride" : "Active while a ride is running", action: nil, keyEquivalent: "")
        note.isEnabled = false
        shortcuts.addItem(.separator())
        shortcuts.addItem(note)
        let sc = NSMenuItem(title: "Shortcuts", action: nil, keyEquivalent: "")
        sc.submenu = shortcuts
        menu.addItem(sc)

        let login = item("Start at login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        login.isEnabled = Bundle.main.bundleIdentifier != nil   // only from the installed app
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit SprintShift Overlay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func toggleBar() { bar?.hiddenByUser.toggle() }
    @objc private func resetPosition() { bar?.resetPosition() }
    @objc private func openSprintShift() { bridge.showSprintShift() }
    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { bar?.choose(display: id) }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Start at login could not be changed"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    // MARK: - --raw: the plain panel

    private func startRaw() {
        rawModel.send = { [weak self] cmd in
            self?.bridge.run(cmd) { [weak self] _ in self?.poller?.refreshSoon() }
        }
        let panel = BarPanel(contentView: FirstClickHostingView(rootView: RawPanelView(model: rawModel)))
        rawPanel = panel
        if let screen = NSScreen.main {
            let size = panel.contentView?.fittingSize ?? panel.frame.size
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.maxY - size.height - 8))
        }
        let poller = Poller(bridge: bridge) { [weak self] status, stale in
            guard let self else { return }
            self.rawStatus = status
            self.rawModel.status = status
            self.rawModel.stale = stale
            self.updateRawVisibility()
        }
        self.poller = poller
        poller.start()
    }

    private func updateRawVisibility() {
        guard let panel = rawPanel else { return }
        let chromeFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ChromeBridge.chromeBundleID
        switch rawStatus {
        case .chromeNotRunning, .noTab: panel.orderOut(nil)
        default:
            if chromeFront { panel.orderOut(nil) } else {
                panel.setContentSize(panel.contentView?.fittingSize ?? panel.frame.size)
                panel.orderFrontRegardless()
            }
        }
    }
}
