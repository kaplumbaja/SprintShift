import CoreGraphics

/// Where the bar sits on a screen: a snap zone, or anywhere.
public enum SnapZone: String, Codable, Sendable, Equatable {
    case top          // hangs from the screen's top edge (on the notch row), square top corners
    case topLeft, topRight
    case bottom       // above the Dock and subtitles
    case free
}

public enum Snapping {
    /// How close (pt) a drag must come to a spot to snap to it.
    public static let distance: CGFloat = 24
    /// Bottom zone: this far above the screen's bottom edge, clear of the Dock and subtitles.
    public static let bottomInset: CGFloat = 140

    /// The zone a dragged frame falls into on a screen (`screen` is the whole screen, menu bar included).
    public static func zone(for frame: CGRect, on screen: CGRect) -> SnapZone {
        let nearTop = abs(screen.maxY - frame.maxY) <= distance
        let nearLeft = abs(frame.minX - screen.minX) <= distance
        let nearRight = abs(screen.maxX - frame.maxX) <= distance
        if nearTop && nearLeft { return .topLeft }
        if nearTop && nearRight { return .topRight }
        if nearTop { return .top }
        if abs(frame.minY - (screen.minY + bottomInset)) <= distance { return .bottom }
        return .free
    }

    /// The frame snapped into its zone (a free frame is only kept on screen).
    public static func snapped(_ frame: CGRect, to zone: SnapZone, on screen: CGRect) -> CGRect {
        var f = frame
        switch zone {
        case .top: f.origin.y = screen.maxY - f.height
        case .topLeft: f.origin = CGPoint(x: screen.minX, y: screen.maxY - f.height)
        case .topRight: f.origin = CGPoint(x: screen.maxX - f.width, y: screen.maxY - f.height)
        case .bottom: f.origin.y = screen.minY + bottomInset
        case .free: break
        }
        return keptOnScreen(f, screen)
    }

    /// Square top corners when hanging from the top edge.
    public static func squareTopCorners(_ zone: SnapZone) -> Bool {
        zone == .top || zone == .topLeft || zone == .topRight
    }

    /// The new frame when the bar changes size (buttons, the second line): it grows away from the
    /// nearest screen edges, so the edge near the screen's side stays put and nothing goes off screen.
    public static func resized(_ frame: CGRect, to size: CGSize, zone: SnapZone, on screen: CGRect) -> CGRect {
        let anchorRight: Bool
        switch zone {
        case .topLeft: anchorRight = false
        case .topRight: anchorRight = true
        default: anchorRight = frame.midX > screen.midX
        }
        let anchorTop = frame.midY > screen.midY
        let x = anchorRight ? frame.maxX - size.width : frame.minX
        let y = anchorTop ? frame.maxY - size.height : frame.minY
        return keptOnScreen(CGRect(origin: CGPoint(x: x, y: y), size: size), screen)
    }

    static func keptOnScreen(_ f: CGRect, _ screen: CGRect) -> CGRect {
        var r = f
        r.origin.x = min(max(r.minX, screen.minX), screen.maxX - r.width)
        r.origin.y = min(max(r.minY, screen.minY), screen.maxY - r.height)
        return r
    }
}
