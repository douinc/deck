import SwiftUI

/// Where the computer dock sits: attached to a screen edge, or floating.
struct DockPlacement: Codable, Equatable {
    enum Edge: String, Codable {
        case left, right, top, bottom
        var isVertical: Bool { self == .left || self == .right }
    }

    /// The edge it is attached to. A floating dock keeps the direction it had there.
    var edge: Edge = .right
    /// Along the dock's direction: 0 at the top or left end of the screen, 1 at the other
    var position: Double = 0.7
    /// Across it, the same way. Nil while attached to the edge.
    var floating: Double?
    var display: CGDirectDisplayID?

    private static let key = "computerDockPlacement"

    static func load() -> DockPlacement {
        UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(DockPlacement.self, from: $0) } ?? DockPlacement()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    var screen: NSScreen? {
        NSScreen.screens.first { $0.displayID == display } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// The dock's window frame for a dock `length` long.
    func frame(length: CGFloat) -> NSRect {
        guard let area = screen?.visibleFrame else { return .zero }
        let depth = DockMetrics.depth
        if let floating {
            let along = CGFloat(position), across = CGFloat(floating)
            return edge.isVertical
                ? NSRect(x: area.minX + (area.width - depth) * across,
                         y: area.maxY - length - (area.height - length) * along, width: depth, height: length)
                : NSRect(x: area.minX + (area.width - length) * along,
                         y: area.maxY - depth - (area.height - depth) * across, width: length, height: depth)
        }
        if edge.isVertical {
            let y = area.maxY - length - (area.height - length) * position
            return NSRect(x: edge == .left ? area.minX : area.maxX - depth, y: y, width: depth, height: length)
        }
        let x = area.minX + (area.width - length) * position
        return NSRect(x: x, y: edge == .bottom ? area.minY : area.maxY - depth, width: length, height: depth)
    }

    /// Follows a drag: attaches to an edge the cursor is close to, floats elsewhere.
    /// `grab` is where the dock was picked up, 0 to 1 along and across it.
    mutating func move(to cursor: NSPoint, tiles: Int, grab: CGPoint) {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(cursor, $0.frame, false) }) else { return }
        let area = screen.visibleFrame
        let distances: [(edge: Edge, distance: CGFloat)] = [
            (.left, cursor.x - area.minX), (.right, area.maxX - cursor.x),
            (.bottom, cursor.y - area.minY), (.top, area.maxY - cursor.y)
        ].map { side, distance in
            // Favor the edge it is on, so a corner doesn't flip back and forth
            (side, side == edge && floating == nil && screen.displayID == display ? distance - 20 : distance)
        }
        let nearest = distances.min { $0.distance < $1.distance }!
        let attaches = nearest.distance < DockMetrics.attachDistance
        if attaches { edge = nearest.edge }
        display = screen.displayID

        func fraction(_ start: CGFloat, _ room: CGFloat) -> Double { room > 0 ? min(max(start / room, 0), 1) : 0 }
        let fromLeft = cursor.x - area.minX, fromTop = area.maxY - cursor.y
        let length = DockMetrics.length(tiles: tiles, floating: !attaches), depth = DockMetrics.depth
        let (along, across) = edge.isVertical ? (fromTop, fromLeft) : (fromLeft, fromTop)
        let (alongRoom, acrossRoom) = edge.isVertical ? (area.height, area.width) : (area.width, area.height)
        position = fraction(along - length * grab.x, alongRoom - length)
        floating = attaches ? nil : fraction(across - depth * grab.y, acrossRoom - depth)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}

enum DockMetrics {
    static let depth: CGFloat = 62
    static let tile: CGFloat = 40
    static let spacing: CGFloat = 12
    static let flare: CGFloat = 22
    static let padding: CGFloat = 12
    static let addButton: CGFloat = 24
    /// A drag this close to an edge attaches the dock to it
    static let attachDistance: CGFloat = 50

    /// Room at each end: the curves into the edge, if attached to one, and padding
    static func end(floating: Bool) -> CGFloat { floating ? padding : flare + padding }

    static func length(tiles: Int, floating: Bool) -> CGFloat {
        end(floating: floating) * 2 + CGFloat(tiles) * (tile + spacing) + addButton
    }

    /// The middle of a tile, measured along the dock.
    static func center(ofTile index: Int, floating: Bool) -> CGFloat {
        end(floating: floating) + CGFloat(index) * (tile + spacing) + tile / 2
    }
}

/// A tab that grows out of a screen edge: both ends curve into the edge.
/// A plain rounded shape while floating.
struct DockShape: Shape {
    let placement: DockPlacement

    func path(in rect: CGRect) -> Path {
        guard placement.floating == nil else {
            return Path(roundedRect: rect, cornerRadius: DockMetrics.flare, style: .continuous)
        }
        let edge = placement.edge
        let along = edge.isVertical ? rect.height : rect.width
        let depth = edge.isVertical ? rect.width : rect.height
        let flare = min(DockMetrics.flare, depth / 2)
        let corner = min(DockMetrics.flare, depth - flare)

        // Drawn as (distance along the edge, distance from the edge)
        func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            switch edge {
            case .left: return CGPoint(x: rect.minX + v, y: rect.minY + u)
            case .right: return CGPoint(x: rect.maxX - v, y: rect.minY + u)
            case .top: return CGPoint(x: rect.minX + u, y: rect.minY + v)
            case .bottom: return CGPoint(x: rect.minX + u, y: rect.maxY - v)
            }
        }

        var path = Path()
        path.move(to: point(0, 0))
        path.addQuadCurve(to: point(flare, flare), control: point(flare, 0))
        path.addLine(to: point(flare, depth - corner))
        path.addQuadCurve(to: point(flare + corner, depth), control: point(flare, depth))
        path.addLine(to: point(along - flare - corner, depth))
        path.addQuadCurve(to: point(along - flare, depth - corner), control: point(along - flare, depth))
        path.addLine(to: point(along - flare, flare))
        path.addQuadCurve(to: point(along, 0), control: point(along - flare, 0))
        path.closeSubpath()
        return path
    }
}

extension View {
    /// Liquid Glass on macOS 26, a translucent material before it.
    @ViewBuilder
    func dockGlass<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.primary.opacity(0.12)))
        }
    }
}
