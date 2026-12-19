import AppKit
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
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let bridge = ChromeBridge()
    private let model = PanelModel()
    private var poller: Poller!
    private var panel: BarPanel!
    private var statusItem: NSStatusItem!
    private let statusLine = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private let alwaysShowItem = NSMenuItem(title: "Show panel while Chrome is in front", action: #selector(toggleAlwaysShow), keyEquivalent: "")
    private var alwaysShow = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.send = { [weak self] cmd in
            guard let self else { return }
            self.bridge.run(cmd) { [weak self] _ in self?.poller.refreshSoon() }
        }
        let host = FirstClickHostingView(rootView: RawPanelView(model: model))
        panel = BarPanel(contentView: host)
        placeTopCentre()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bicycle", accessibilityDescription: "SprintShift Overlay")
        let menu = NSMenu()
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        alwaysShowItem.target = self
        menu.addItem(alwaysShowItem)
        let open = NSMenuItem(title: "Open SprintShift", action: #selector(openSprintShift), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit SprintShift Overlay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateVisibility() }
        }

        poller = Poller(bridge: bridge) { [weak self] status, stale in
            guard let self else { return }
            self.model.status = status
            self.model.stale = stale
            self.statusLine.title = stale ? "SprintShift not responding" : status.message
            self.updateVisibility()
        }
        poller.start()   // the first look at Chrome asks macOS for permission right away
    }

    private var chromeInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ChromeBridge.chromeBundleID
    }

    private func updateVisibility() {
        let show: Bool
        switch model.status {
        case .chromeNotRunning, .noTab: show = false
        default: show = alwaysShow || !chromeInFront
        }
        if show {
            panel.setContentSize(panel.contentView?.fittingSize ?? panel.frame.size)
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    private func placeTopCentre() {
        guard let screen = NSScreen.main else { return }
        let size = panel.contentView?.fittingSize ?? panel.frame.size
        let f = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 8))
    }

    @objc private func toggleAlwaysShow() {
        alwaysShow.toggle()
        alwaysShowItem.state = alwaysShow ? .on : .off
        updateVisibility()
    }

    @objc private func openSprintShift() { bridge.showSprintShift() }
}
