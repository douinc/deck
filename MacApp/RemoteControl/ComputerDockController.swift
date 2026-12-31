import SwiftUI
import Combine

/// Owns the windows of the computer dock: the dock itself, the status card
/// beside it and the glow around each screen.
final class ComputerDockController: ObservableObject {
    @Published private(set) var placement = DockPlacement.load()
    /// Being dragged, or held long enough to be
    @Published private(set) var isLifted = false

    /// Room around the status card for its shadow
    static let cardMargin: CGFloat = 14

    private let service: RemoteControlService
    private var dockPanel: DockPanel?
    private var cardPanel: NSPanel?
    private var cardHost: NSHostingController<ControlStatusView>?
    private var glowWindows: [NSWindow] = []
    private var glowTint: RemoteComputer.Tint?
    private var hovered: RemoteComputer?
    /// Where the dock was picked up, along and across it
    private var grab: CGPoint?
    private var cancellables = Set<AnyCancellable>()

    init(service: RemoteControlService) {
        self.service = service
    }

    func start() {
        service.focusDock = { [weak self] in self?.dockPanel?.makeKeyAndOrderFront(nil) }
        // objectWillChange fires before the change: look again once it is made
        service.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.removeGlow()
                self?.refresh()
            }
            .store(in: &cancellables)
        refresh()
    }

    // MARK: - From the dock's view

    func hover(_ computer: RemoteComputer, _ inside: Bool) {
        if inside {
            hovered = computer
        } else if hovered?.id == computer.id {
            hovered = nil
        }
        refresh()
    }

    // MARK: - Dragging

    /// Picked up, by holding the mouse down or by starting to move it.
    private func lift(at cursor: NSPoint) {
        guard let frame = dockPanel?.frame else { return }
        let x = (cursor.x - frame.minX) / frame.width, y = (frame.maxY - cursor.y) / frame.height
        grab = placement.edge.isVertical ? CGPoint(x: y, y: x) : CGPoint(x: x, y: y)
        isLifted = true
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        refresh()
    }

    private func drag(to cursor: NSPoint) {
        guard let grab else { return }
        var moved = placement
        moved.move(to: cursor, tiles: service.computers.count, grab: grab)
        guard moved != placement else { return }
        if moved.floating == nil, placement.floating != nil {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        placement = moved
        refresh()
    }

    private func drop() {
        grab = nil
        isLifted = false
        placement.save()
        refresh()
    }

    // MARK: - Windows

    private var length: CGFloat { DockMetrics.length(tiles: service.computers.count, floating: placement.floating != nil) }

    private func refresh() {
        guard service.isEnabled else {
            dockPanel?.orderOut(nil)
            cardPanel?.orderOut(nil)
            removeGlow()
            return
        }
        let panel = dockPanel ?? makeDockPanel()
        panel.setFrame(placement.frame(length: length), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
        refreshCard(beside: panel.frame)
        refreshGlow()
    }

    private func makeDockPanel() -> DockPanel {
        let panel = DockPanel()
        panel.capture = service.capture
        panel.onLift = { [weak self] in self?.lift(at: $0) }
        panel.onDrag = { [weak self] in self?.drag(to: $0) }
        panel.onDrop = { [weak self] in self?.drop() }
        panel.contentView = FirstClickHostingView(rootView: ComputerDockView(service: service, dock: self))
        dockPanel = panel
        return panel
    }

    private func refreshCard(beside dock: NSRect) {
        let hovered = grab == nil ? service.computers.first { $0.id == self.hovered?.id } : nil
        guard service.activeComputer != nil || service.notice != nil || hovered != nil else {
            cardPanel?.orderOut(nil)
            return
        }
        let panel = cardPanel ?? {
            let panel = DockPanel()
            panel.ignoresMouseEvents = true
            cardPanel = panel
            return panel
        }()
        let view = ControlStatusView(service: service, hovered: hovered)
        let host = cardHost ?? {
            let host = NSHostingController(rootView: view)
            host.sizingOptions = []   // The panel's frame is set here, not by SwiftUI
            panel.contentView = host.view
            cardHost = host
            return host
        }()
        host.rootView = view
        let size = host.sizeThatFits(in: NSSize(width: 10_000, height: 10_000))
        panel.setFrame(cardFrame(size: size, dock: dock, about: service.activeComputer ?? hovered), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// Beside the computer it is about, on the side away from the screen's edge.
    private func cardFrame(size: NSSize, dock: NSRect, about computer: RemoteComputer?) -> NSRect {
        let along = service.computers.firstIndex { $0.id == computer?.id }
            .map { DockMetrics.center(ofTile: $0, floating: placement.floating != nil) } ?? length / 2
        var origin: NSPoint
        switch cardSide(dock) {
        case .left: origin = NSPoint(x: dock.maxX, y: dock.maxY - along - size.height / 2)
        case .right: origin = NSPoint(x: dock.minX - size.width, y: dock.maxY - along - size.height / 2)
        case .top: origin = NSPoint(x: dock.minX + along - size.width / 2, y: dock.minY - size.height)
        case .bottom: origin = NSPoint(x: dock.minX + along - size.width / 2, y: dock.maxY)
        }
        if let area = placement.screen?.visibleFrame {
            origin.x = min(max(origin.x, area.minX), area.maxX - size.width)
            origin.y = min(max(origin.y, area.minY), area.maxY - size.height)
        }
        return NSRect(origin: origin, size: size)
    }

    /// The dock's edge, or for a floating dock the one it is nearer to, so
    /// the card goes where there is more room.
    private func cardSide(_ dock: NSRect) -> DockPlacement.Edge {
        guard placement.floating != nil, let area = placement.screen?.visibleFrame else { return placement.edge }
        if placement.edge.isVertical { return dock.midX < area.midX ? .left : .right }
        return dock.midY < area.midY ? .bottom : .top
    }

    private func refreshGlow() {
        guard service.isLive, let tint = service.activeComputer?.tint else { return removeGlow() }
        guard glowTint != tint else { return }
        removeGlow()
        glowTint = tint
        glowWindows = NSScreen.screens.map { screen in
            let window = DockPanel()
            window.ignoresMouseEvents = true
            window.contentView = NSHostingView(rootView: ScreenGlowView(color: tint.color))
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            return window
        }
        // The dock and its card stay on top of the glow
        cardPanel?.orderFrontRegardless()
        dockPanel?.orderFrontRegardless()
    }

    private func removeGlow() {
        glowWindows.forEach { $0.orderOut(nil) }
        glowWindows = []
        glowTint = nil
    }
}

// MARK: - Windows

/// A clear panel above other apps, on every Space, that doesn't activate Deck.
final class DockPanel: NSPanel {
    /// Offered every key press this panel receives while capturing
    weak var capture: RemoteInputCapture?

    // Dragging, with the cursor's place on the screen
    var onLift: ((NSPoint) -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onDrop: (() -> Void)?
    private var pressedAt: NSPoint?
    private var isLifted = false
    private var holdTimer: Timer?
    private static let holdToLift: TimeInterval = 0.35

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { !ignoresMouseEvents }

    /// Borderless windows may otherwise be pushed below the menu bar
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if !forward(event), !dragged(event) { super.sendEvent(event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        forward(event) || super.performKeyEquivalent(with: event)
    }

    /// Handled here and not by SwiftUI, because the window moves with the drag.
    private func dragged(_ event: NSEvent) -> Bool {
        guard onDrag != nil else { return false }
        let cursor = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            pressedAt = cursor
            let timer = Timer(timeInterval: Self.holdToLift, repeats: false) { [weak self] _ in self?.lift() }
            RunLoop.main.add(timer, forMode: .common)
            holdTimer = timer
            return false
        case .leftMouseDragged:
            guard let pressedAt else { return false }
            if !isLifted, hypot(cursor.x - pressedAt.x, cursor.y - pressedAt.y) > 4 { lift() }
            if isLifted { onDrag?(cursor) }
            return isLifted
        case .leftMouseUp:
            holdTimer?.invalidate()
            pressedAt = nil
            guard isLifted else { return false }
            isLifted = false
            onDrop?()
            // The computer under the cursor saw the press. Let it go far away, so it isn't a click.
            if let away = NSEvent.mouseEvent(
                with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000), modifierFlags: [],
                timestamp: event.timestamp, windowNumber: windowNumber, context: nil,
                eventNumber: event.eventNumber, clickCount: 1, pressure: 0
            ) { super.sendEvent(away) }
            return true
        default:
            return false
        }
    }

    private func lift() {
        holdTimer?.invalidate()
        guard let pressedAt, !isLifted else { return }
        isLifted = true
        onLift?(pressedAt)
    }

    private func forward(_ event: NSEvent) -> Bool {
        guard let capture, capture.isActive, [.keyDown, .keyUp, .flagsChanged].contains(event.type),
              let cgEvent = event.cgEvent else { return false }
        // The tap lets modifiers through, so these may come a second time
        capture.handle(cgEvent.type, cgEvent)
        return true
    }
}

/// Reacts to the first click even though Deck isn't the active app.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
