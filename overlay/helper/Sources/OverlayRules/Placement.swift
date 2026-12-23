import CoreGraphics

/// Where the bar sits on one display: its snap zone and its corner's offset from the screen's corner.
public struct SavedPlacement: Codable, Sendable, Equatable {
    public var zone: SnapZone
    public var x: Double
    public var y: Double
    /// The bar's size when it was placed (missing from older saves): other sizes grow from this frame.
    public var width: Double?
    public var height: Double?
    public init(zone: SnapZone, x: Double, y: Double, width: Double? = nil, height: Double? = nil) {
        self.zone = zone; self.x = x; self.y = y; self.width = width; self.height = height
    }
}

/// Every display's saved placement, and the display chosen for the bar.
public struct PlacementBook: Codable, Sendable, Equatable {
    public var byDisplay: [String: SavedPlacement] = [:]
    public var chosenDisplay: String?
    public init() {}

    /// The display to use: the chosen one while it is connected, else the main one.
    public func display(connected: [String], main: String) -> String {
        if let c = chosenDisplay, connected.contains(c) { return c }
        return main
    }

    /// The display's own placement, else the main display's, else none (the top edge).
    public func placement(for display: String, main: String) -> SavedPlacement? {
        byDisplay[display] ?? byDisplay[main]
    }

    public mutating func save(_ frame: CGRect, zone: SnapZone, display: String, screen: CGRect) {
        byDisplay[display] = SavedPlacement(zone: zone, x: Double(frame.minX - screen.minX), y: Double(frame.minY - screen.minY),
                                            width: Double(frame.width), height: Double(frame.height))
    }

    public mutating func reset(display: String) { byDisplay[display] = nil }

    /// The bar's frame for a size on a screen: the saved place, grown from the size it was placed with,
    /// snapped and kept on screen. The same size always gives the same frame, whatever came before;
    /// with nothing saved, the middle of the top edge.
    public static func frame(size: CGSize, placement: SavedPlacement?, screen: CGRect) -> (CGRect, SnapZone) {
        guard let p = placement else {
            let f = CGRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height)
            return (Snapping.snapped(f, to: .top, on: screen), .top)
        }
        let placed = CGRect(x: screen.minX + p.x, y: screen.minY + p.y, width: p.width ?? size.width, height: p.height ?? size.height)
        let f = Snapping.resized(placed, to: size, zone: p.zone, on: screen)
        return (Snapping.snapped(f, to: p.zone, on: screen), p.zone)
    }
}
