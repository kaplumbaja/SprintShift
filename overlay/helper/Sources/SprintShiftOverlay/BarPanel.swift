import AppKit
import SwiftUI

/// The floating window: over every Space, full-screen ones included, and never takes the keyboard.
final class BarPanel: NSPanel {
    init(contentView view: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 620, height: 140),
                   styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovableByWindowBackground = false   // the bar's own drag moves it, snaps it and saves its place
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        contentView = view
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A hosting view whose buttons work on the first click, without activating the app.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
