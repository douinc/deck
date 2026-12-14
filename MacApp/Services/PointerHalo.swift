import AppKit

/// A click-through ring around the pointer hotspot, above full-screen slides.
final class PointerHalo {
    private let window: NSWindow
    private let ring = CALayer()

    init() {
        let frame = CGRect(x: 0, y: 0, width: 64, height: 64)
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.contentView?.wantsLayer = true
        ring.position = CGPoint(x: frame.midX, y: frame.midY)
        ring.borderWidth = 2
        ring.borderColor = NSColor.controlAccentColor.cgColor
        ring.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.13).cgColor
        ring.shadowColor = NSColor.black.cgColor
        ring.shadowOpacity = 0.45
        ring.shadowOffset = .zero
        ring.shadowRadius = 2
        window.contentView?.layer?.addSublayer(ring)
    }

    func update(at point: CGPoint, strength: CGFloat) {
        guard strength > 0, let primary = NSScreen.screens.first else {
            if window.isVisible { window.orderOut(nil) }
            return
        }
        // Quartz coordinates start at the top left of the primary screen.
        window.setFrameOrigin(CGPoint(x: point.x - 32, y: primary.frame.maxY - point.y - 32))
        let radius = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 15 : 23 - 9 * strength
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        ring.cornerRadius = radius
        ring.opacity = Float(0.9 * strength)
        CATransaction.commit()
        if !window.isVisible { window.orderFrontRegardless() }
    }
}
