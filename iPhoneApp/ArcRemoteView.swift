import SwiftUI

// MARK: - Handedness
enum Handedness: String, CaseIterable, Identifiable {
    case left, right

    static let storageKey = "handedness"

    var id: String { rawValue }
    var label: LocalizedStringKey { self == .left ? "Left" : "Right" }
}

// MARK: - Arc Layout
/// Geometry for controls laid out on arcs swept by the holding hand's thumb.
///
/// The pivot sits just outside the bottom corner on the holding side, roughly
/// where the base of the thumb rests. Angles are measured at the pivot from the
/// bottom edge: 0° reaches straight across the screen, 90° straight up.
struct ArcLayout {
    let size: CGSize
    let hand: Handedness

    /// Scale reference: screen width, capped so the arcs fit short screens
    var unit: CGFloat { min(size.width, size.height * 0.55) }

    var pivot: CGPoint {
        CGPoint(x: hand == .right ? size.width + unit * 0.05 : -unit * 0.05, y: size.height)
    }

    var innerRadius: CGFloat { unit * ArcControl.Ring.inner.radius }   // Primary row: thumb at rest
    var outerRadius: CGFloat { unit * ArcControl.Ring.outer.radius }   // Secondary row: thumb extended

    // Golden spacing: each step outward from the thumb is the previous one
    // divided by φ — inner row → outer row → timer arc → readout.
    static let phi: CGFloat = 1.618034

    var timerRadius: CGFloat { outerRadius + (outerRadius - innerRadius) / Self.phi }
    var readoutRadius: CGFloat { timerRadius + (timerRadius - outerRadius) / Self.phi }

    /// Side margin shared by the readout and both ends of the timer arc
    let margin: CGFloat = 24

    /// The timer arc runs edge to edge: these are the angles where it meets the margins
    var timerStartDegrees: Double {
        let across = size.width + unit * 0.05 - margin
        return max(25, acos(min(1, Double(across / timerRadius))) * 180 / .pi)
    }
    var timerEndDegrees: Double {
        let across = unit * 0.05 + margin
        return acos(min(1, Double(across / timerRadius))) * 180 / .pi
    }

    /// Top-left origin for a readout of the given size, placed so its corner
    /// nearest the arc rests on the readout radius.
    func readoutOrigin(for readout: CGSize) -> CGPoint {
        let across = size.width + unit * 0.05 - margin - readout.width   // Inner corner, from the pivot
        let reach = readoutRadius
        let up = across < reach ? (reach * reach - across * across).squareRoot() : 0
        let top = max(16, pivot.y - up - readout.height)
        return CGPoint(x: hand == .right ? margin : size.width - margin - readout.width, y: top)
    }

    var primaryDiameter: CGFloat { unit * 0.235 }
    var secondaryDiameter: CGFloat { unit * 0.175 }

    func point(radius: CGFloat, degrees: Double) -> CGPoint {
        let angle = degrees * .pi / 180
        let across = radius * cos(angle)
        return CGPoint(
            x: hand == .right ? pivot.x - across : pivot.x + across,
            y: pivot.y - radius * sin(angle)
        )
    }

    /// Hand- and device-independent position: distance from the pivot in units,
    /// x across the screen and y up. Saved layouts use this, so they mirror
    /// with the holding hand and scale to other screen sizes.
    func normalized(_ point: CGPoint) -> CGPoint {
        let across = hand == .right ? pivot.x - point.x : point.x - pivot.x
        return CGPoint(x: across / unit, y: (pivot.y - point.y) / unit)
    }

    func point(normalized: CGPoint) -> CGPoint {
        let across = normalized.x * unit
        return CGPoint(
            x: hand == .right ? pivot.x - across : pivot.x + across,
            y: pivot.y - normalized.y * unit
        )
    }

    /// Arc centered on the pivot. Starts at the far (low-angle) end.
    func arc(radius: CGFloat, from start: Double, to end: Double) -> Path {
        let steps = 48
        var path = Path()
        for step in 0...steps {
            let degrees = start + (end - start) * Double(step) / Double(steps)
            let p = point(radius: radius, degrees: degrees)
            if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }
}

// MARK: - Arc Controls
enum ArcControl: String, CaseIterable, Identifiable {
    case previous, next, pointer, resetTimer, toggleTimer, settings, keyboard, scroll, keepAwake, rightClick
    case blackScreen, startSlideshow, endSlideshow

    /// Hidden until the user adds them from the Hidden row in arrange mode
    static let optional: Set<ArcControl> = [.rightClick, .blackScreen, .startSlideshow, .endSlideshow]

    enum Ring {
        case base, pocket, inner, outer

        /// Distance from the pivot, in units of `ArcLayout.unit`. The pocket
        /// lies inside the inner row, one golden step toward the thumb's base,
        /// and the base row one more.
        var radius: CGFloat {
            switch self {
            case .base: return 0.70 / ArcLayout.phi / ArcLayout.phi
            case .pocket: return 0.70 / ArcLayout.phi
            case .inner: return 0.70
            case .outer: return 1.08
            }
        }
    }

    var id: String { rawValue }

    /// Inner arc holds slide control and the pointer, under the resting thumb;
    /// the outer arc holds timer, screen, settings and the keyboard, a thumb
    /// stretch away. Scroll and the optional right click tuck into the pocket
    /// under the main button. The optional slideshow buttons fill the corners
    /// the others leave free.
    /// `ArcArrangement` swaps the main button into Next's place.
    var ring: Ring {
        switch self {
        case .previous, .next, .pointer: return .inner
        case .resetTimer, .toggleTimer, .keepAwake, .settings, .keyboard, .startSlideshow, .endSlideshow: return .outer
        case .scroll, .rightClick: return .pocket
        case .blackScreen: return .base
        }
    }

    /// Settings stays: it is always a way back into arranging
    var isRemovable: Bool { self != .settings }

    /// Held rather than tapped, so a long press on them can't mean "arrange"
    var isHeld: Bool { self == .pointer || self == .scroll }

    /// Acts the moment it is touched, so a slide changes without waiting for
    /// the finger to lift. A long press would change it too: no arranging here
    var actsOnPress: Bool { self == .previous || self == .next }

    /// How the button appears in the list of hidden buttons
    var systemImage: String {
        switch self {
        case .previous: return "chevron.left"
        case .next: return "chevron.right"
        case .pointer: return "cursorarrow.motionlines"
        case .resetTimer: return "arrow.counterclockwise"
        case .toggleTimer: return "play.fill"
        case .settings: return "gearshape"
        case .keyboard: return "keyboard"
        case .scroll: return "arrow.up.and.down"
        case .keepAwake: return "sun.max.fill"
        case .rightClick: return "contextualmenu.and.cursorarrow"
        case .blackScreen: return "eye.slash"
        case .startSlideshow: return "play.rectangle"
        case .endSlideshow: return "xmark.rectangle"
        }
    }

    var label: String {
        switch self {
        case .previous: return String(localized: "Previous")
        case .next: return String(localized: "Next")
        case .pointer: return String(localized: "Pointer")
        case .resetTimer: return String(localized: "Reset timer")
        case .toggleTimer: return String(localized: "Start timer")
        case .settings: return String(localized: "Settings")
        case .keyboard: return String(localized: "Keyboard")
        case .scroll: return String(localized: "Scroll")
        case .keepAwake: return String(localized: "Keep screen on")
        case .rightClick: return String(localized: "Right click")
        case .blackScreen: return String(localized: "Black screen")
        case .startSlideshow: return String(localized: "Start slideshow")
        case .endSlideshow: return String(localized: "End slideshow")
        }
    }

    var defaultDegrees: Double {
        switch self {
        case .previous: return 23
        case .next: return 49
        case .pointer: return 75
        case .resetTimer: return 29
        case .toggleTimer: return 41
        case .keepAwake: return 53
        case .settings: return 65
        case .keyboard: return 77
        case .scroll: return 36
        case .rightClick: return 66
        case .blackScreen: return 20
        case .startSlideshow: return 17
        case .endSlideshow: return 6
        }
    }
}

// MARK: - Arc Remote View
struct ArcRemoteView: View {
    @ObservedObject var connectionManager: iPhoneConnectionManager
    @ObservedObject var timer: PresentationTimer

    /// When on, the Next button left-clicks instead of sending the right arrow key
    static let nextClicksKey = "nextButtonClicks"
    /// When on, the phone's screen stays lit while the remote is open
    static let keepScreenOnKey = "keepScreenOn"

    @AppStorage(Handedness.storageKey) private var hand: Handedness = .right
    @AppStorage(ArcRemoteView.nextClicksKey) private var nextClicks = false
    @AppStorage(ArcRemoteView.keepScreenOnKey) private var keepScreenOn = true
    @ObservedObject private var receivers = SavedReceivers.shared
    @StateObject private var pointer = PointerController()
    @StateObject private var keyboard = KeyboardController()
    @StateObject private var scroll = ScrollController()
    @State private var showDisconnectConfirm = false
    @State private var showSettings = false
    @State private var pickingMinutes: Int?
    @State private var readoutSize = CGSize(width: 190, height: 110)
    @State private var isArranging = ArcRemoteView.previewArranging
    @State private var arrangement = ArcArrangement.load()
    /// The button whose size the arrange header is changing
    @State private var selectedControl: ArcControl?
    /// Shown for a moment under the time after the screen button is tapped
    @State private var screenNotice: LocalizedStringKey?
    @State private var screenNoticeID = 0
    @State private var arrangeAfterSettings = false
    @State private var dragOrigins: [ArcControl: CGPoint] = [:]
    @AppStorage("hasSeenRemoteTips") private var hasSeenRemoteTips = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        screen
            .animation(.spring(duration: 0.4), value: hand)
            .animation(.easeOut(duration: 0.15), value: pointer.isActive)
            .animation(.easeOut(duration: 0.15), value: scroll.isActive)
            .animation(.easeOut(duration: 0.2), value: scroll.isLocked)
            .animation(.spring(duration: 0.3), value: arrangement.hidden)
            .animation(.spring(duration: 0.4), value: arrangement.main)
            .animation(.easeOut(duration: 0.2), value: isArranging)
            .animation(.easeOut(duration: 0.25), value: keyboard.isActive)
            .onChange(of: arrangement) { _, arrangement in
                // A drag saves once, when it ends
                if dragOrigins.isEmpty { arrangement.save() }
            }
            .onChange(of: keepScreenOn, initial: true) { _, on in
                UIApplication.shared.isIdleTimerDisabled = on
            }
            .task(id: screenNoticeID) {
                guard screenNotice != nil else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { withAnimation { screenNotice = nil } }
            }
    }

    private var screen: some View {
        ZStack(alignment: .bottom) {
            remote
                // The arcs stay where the thumb expects them; the keyboard covers them
                .ignoresSafeArea(.keyboard)

            if keyboard.isActive {
                KeyPanel(keyboard: keyboard, pointer: pointer, hand: hand)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if scroll.isLocked {
                ScrollLockSurface(scroll: scroll)
                    .transition(.opacity)
            }
        }
        // A long scroll near an edge shouldn't open Control Center or go Home
        .defersSystemGestures(on: scroll.isLocked ? .all : [])
        .background {
            KeyCaptureField(keyboard: keyboard)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background {
            // Soft light from the holding corner, so the arcs read as radiating from the thumb
            RadialGradient(
                colors: [.white.opacity(0.09), .clear],
                center: hand == .right ? .bottomTrailing : .bottomLeading,
                startRadius: 0,
                endRadius: 560
            )
            .ignoresSafeArea()
        }
        .overlay {
            if !hasSeenRemoteTips {
                RemoteTipsOverlay {
                    withAnimation { hasSeenRemoteTips = true }
                }
            }
        }
        .alert("Disconnect?", isPresented: $showDisconnectConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Disconnect", role: .destructive) {
                timer.pause()
                connectionManager.disconnect()
            }
        } message: {
            Text("Your iPhone will stop controlling \(connectedTitle ?? String(localized: "this Mac")). You can reconnect anytime.")
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            if arrangeAfterSettings { startArranging() }
            arrangeAfterSettings = false
        }) {
            RemoteSettingsView(connectionManager: connectionManager, timer: timer, arrangement: $arrangement) { arrangeAfterSettings = true }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            connectionManager.onSnap = { [weak pointer] in pointer?.didSnap() }
            pointer.send = { [weak connectionManager, weak keyboard] message in
                connectionManager?.sendPointer(message)
                // A click can move the Mac's caret out from under what was typed
                if message == .click { keyboard?.caretMoved() }
            }
            keyboard.send = { [weak connectionManager] in connectionManager?.sendKeyboard($0) }
            scroll.send = { [weak connectionManager] in connectionManager?.sendPointer($0) }
            #if DEBUG
            // `-previewLimit <seconds> -previewElapsed <seconds>` stage a timer state for layout work
            let defaults = UserDefaults.standard
            if defaults.double(forKey: "previewLimit") > 0 {
                timer.config.totalDuration = defaults.double(forKey: "previewLimit")
            }
            if defaults.double(forKey: "previewElapsed") > 0 {
                timer.elapsedTime = defaults.double(forKey: "previewElapsed")
            }
            // `-previewTyping` opens with the keyboard up
            if ProcessInfo.processInfo.arguments.contains("-previewSettings") {
                showSettings = true
            }
            if ProcessInfo.processInfo.arguments.contains("-previewTyping") {
                keyboard.open()
            }
            // `-previewRunning` shows the timer running, without the time moving on
            if ProcessInfo.processInfo.arguments.contains("-previewRunning") {
                timer.isRunning = true
            }
            // `-previewPointer` and `-previewScroll` open with that button held
            if ProcessInfo.processInfo.arguments.contains("-previewPointer") {
                pointer.pressBegan()
            }
            if ProcessInfo.processInfo.arguments.contains("-previewScroll") {
                scroll.pressBegan()
            }
            // `-previewScrollLock` opens with scrolling locked
            if ProcessInfo.processInfo.arguments.contains("-previewScrollLock") {
                scroll.lock()
            }
            #endif
        }
        .onDisappear {
            connectionManager.onSnap = nil
            UIApplication.shared.isIdleTimerDisabled = false
            pointer.cancel()
            scroll.unlock(quietly: true)
            keyboard.close()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                pointer.cancel()
                scroll.cancel()
            }
            // Hands the Mac its own input source back while Deck is away
            if phase == .background {
                keyboard.close()
                scroll.unlock(quietly: true)
            }
        }
    }

    private var connectedTitle: String? {
        connectionManager.connectedMacName.map(receivers.title(for:))
    }

    private var remote: some View {
        VStack(spacing: 0) {
            StatusBarView(
                macName: connectedTitle ?? Self.previewName,
                onDisconnect: { showDisconnectConfirm = true }
            )

            GeometryReader { geometry in
                let layout = ArcLayout(size: geometry.size, hand: hand)

                ZStack {
                    if isArranging {
                        // Tapping empty space finishes arranging, like the Home Screen
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { finishArranging() }
                    }

                    TimerArc(layout: layout, timer: timer, pickingMinutes: $pickingMinutes)
                        .allowsHitTesting(!isArranging)
                        .opacity(scroll.isLocked ? 0.15 : isArranging || keyboard.isActive ? 0.4 : 1)

                    if isArranging {
                        ArrangeHeader(alignTrailing: hand == .left,
                                      arrangement: $arrangement,
                                      selected: selectedControl,
                                      onReset: resetArrangement,
                                      onDone: finishArranging)
                            .padding(.horizontal, layout.margin)
                            .padding(.top, 52)
                            .frame(maxWidth: .infinity, maxHeight: .infinity,
                                   alignment: hand == .right ? .topLeading : .topTrailing)
                    } else {
                        let origin = layout.readoutOrigin(for: readoutSize)
                        TimerReadout(timer: timer, pointerActive: pointer.isActive, scrolling: scroll.isActive,
                                     typing: keyboard.isActive, notice: screenNotice,
                                     pickingMinutes: pickingMinutes,
                                     alignTrailing: hand == .left, timeSize: layout.unit * 0.19)
                            .fixedSize()
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { readoutSize = $0 }
                            .position(x: origin.x + readoutSize.width / 2, y: origin.y + readoutSize.height / 2)
                    }

                    controls(layout)

                    if keyboard.isActive {
                        // Tapping what's left of the remote puts the keyboard away
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { keyboard.close() }
                    }
                }
                .coordinateSpace(.named(Self.arcSpace))
                #if DEBUG
                .onAppear { exportLayout(layout, in: geometry) }
                #endif
            }
        }
    }

    /// Debug builds can name the computer in the status bar (`-previewName Studio`)
    private static var previewName: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "previewName")
        #else
        nil
        #endif
    }

    #if DEBUG
    /// `-previewRemote` writes where each button is drawn, in percent of the
    /// screen, so `marketing/capture.py` can put the thumb on it in the films.
    private func exportLayout(_ layout: ArcLayout, in geometry: GeometryProxy) {
        guard ProcessInfo.processInfo.arguments.contains("-previewRemote") else { return }
        let origin = geometry.frame(in: .global).origin
        let screen = UIScreen.main.bounds.size
        var buttons: [String: [String: Double]] = [:]
        for control in ArcControl.allCases where !arrangement.hidden.contains(control) {
            let diameter = arrangement.diameter(of: control, in: layout)
            let center = position(of: control, in: layout, diameter: diameter)
            buttons[control.rawValue] = [
                "x": (origin.x + center.x) / screen.width * 100,
                "y": (origin.y + center.y) / screen.height * 100,
                "size": diameter / screen.width * 100,
            ]
        }
        let file = URL.cachesDirectory.appending(path: "preview-layout.json")
        try? JSONSerialization.data(withJSONObject: buttons, options: [.prettyPrinted, .sortedKeys]).write(to: file)
    }
    #endif

    // MARK: - Controls

    private static let arcSpace = "arcRemote"

    private func controls(_ layout: ArcLayout) -> some View {
        // Whichever held button is down; the rest step back while it works
        let busy: ArcControl? = pointer.isActive ? .pointer : scroll.isActive ? .scroll : nil

        return ForEach(ArcControl.allCases.filter { !arrangement.hidden.contains($0) }) { control in
            let diameter = arrangement.diameter(of: control, in: layout)

            controlBody(control, diameter: diameter)
                .allowsHitTesting(!isArranging)
                .overlay {
                    if isArranging && control == selectedControl {
                        Circle().strokeBorder(TimerTint.onTrack, lineWidth: 3).padding(-5)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if isArranging && control.isRemovable {
                        RemoveBadge(label: String(localized: "Hide \(control.label)")) {
                            Haptics.shared.play(.key)
                            hide(control)
                        }
                    }
                }
                .modifier(Wobble(active: isArranging, seed: Double(control.defaultDegrees)))
                .frame(width: diameter, height: diameter)
                .contentShape(Circle())
                .gesture(isArranging ? moveGesture(control, layout: layout, diameter: diameter) : nil)
                .simultaneousGesture(canStartArranging(from: control) ? arrangeGesture : nil)
                .opacity(scroll.isLocked ? 0 : (busy != nil && control != busy) || keyboard.isActive ? 0.3 : 1)
                .zIndex(control == selectedControl ? 1 : 0)
                .position(position(of: control, in: layout, diameter: diameter))
                .transition(.scale(scale: 0.4).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func controlBody(_ control: ArcControl, diameter: CGFloat) -> some View {
        let prominent = control == arrangement.main

        switch control {
        case .previous:
            ArcButton(systemImage: "chevron.left", label: "Previous", diameter: diameter, prominent: prominent,
                      actsOnPress: control.actsOnPress) {
                connectionManager.previousSlide()
            }
        case .next:
            ArcButton(systemImage: "chevron.right", label: "Next", diameter: diameter, prominent: prominent,
                      actsOnPress: control.actsOnPress) {
                if nextClicks { connectionManager.click() } else { connectionManager.nextSlide() }
            }
        case .pointer:
            PointerButton(pointer: pointer, diameter: diameter, prominent: prominent)
        case .resetTimer:
            ArcButton(systemImage: "arrow.counterclockwise", label: "Reset timer", diameter: diameter, prominent: prominent) {
                Haptics.shared.play(.command)
                timer.reset()
            }
        case .toggleTimer:
            ArcButton(
                systemImage: timer.isRunning ? "pause.fill" : "play.fill",
                label: timer.isRunning ? "Pause timer" : "Start timer",
                diameter: diameter,
                prominent: prominent,
                tint: timer.isRunning ? .orange : .green
            ) {
                Haptics.shared.play(.command)
                timer.toggle()
            }
        case .settings:
            ArcButton(systemImage: "gearshape", label: "Settings", diameter: diameter, prominent: prominent) {
                Haptics.shared.play(.command)
                showSettings = true
            }
        case .keyboard:
            ArcButton(systemImage: "keyboard", label: "Keyboard", diameter: diameter, prominent: prominent) {
                Haptics.shared.play(.command)
                keyboard.open()
            }
        case .scroll:
            ScrollButton(scroll: scroll, diameter: diameter, prominent: prominent)
        case .keepAwake:
            ArcButton(
                systemImage: keepScreenOn ? "sun.max.fill" : "moon.zzz",
                label: "Keep screen on",
                diameter: diameter,
                prominent: prominent,
                tint: keepScreenOn ? TimerTint.wrapUp : .white
            ) {
                keepScreenOn.toggle()
                Haptics.shared.play(.command)
                withAnimation { screenNotice = keepScreenOn ? "Screen stays on" : "Screen can turn off" }
                screenNoticeID += 1
            }
            .accessibilityValue(keepScreenOn ? "On" : "Off")
        case .rightClick:
            ArcButton(systemImage: control.systemImage, label: "Right click", diameter: diameter, prominent: prominent) {
                connectionManager.rightClick()
            }
        case .blackScreen:
            ArcButton(systemImage: control.systemImage, label: "Black screen", diameter: diameter, prominent: prominent) {
                connectionManager.sendCommand(.blackScreen)
            }
        case .startSlideshow:
            ArcButton(systemImage: control.systemImage, label: "Start slideshow", diameter: diameter, prominent: prominent) {
                connectionManager.sendCommand(.startPresentation)
            }
        case .endSlideshow:
            ArcButton(systemImage: control.systemImage, label: "End slideshow", diameter: diameter, prominent: prominent) {
                connectionManager.sendCommand(.endPresentation)
            }
        }
    }

    /// Where the button is drawn: its saved place, nudged so that all of it
    /// stays on screen however large it was made
    private func position(of control: ArcControl, in layout: ArcLayout, diameter: CGFloat) -> CGPoint {
        clamped(layout.point(normalized: arrangement.normalizedPosition(of: control)), diameter: diameter, in: layout)
    }

    private func clamped(_ point: CGPoint, diameter: CGFloat, in layout: ArcLayout) -> CGPoint {
        let inset = diameter / 2 + 4
        return CGPoint(x: min(max(point.x, inset), max(inset, layout.size.width - inset)),
                       y: min(max(point.y, inset), max(inset, layout.size.height - inset)))
    }

    // MARK: - Arranging

    /// Debug builds can open straight into arrange mode (`-previewArranging`)
    private static var previewArranging: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewArranging")
        #else
        false
        #endif
    }

    /// The pointer and scroll buttons are excluded because holding them is how
    /// they work, and the slide buttons because they act on touch. Arranging is also locked while the timer runs, so a thumb
    /// resting on a button mid-talk can't put the remote into edit mode.
    private func canStartArranging(from control: ArcControl) -> Bool {
        !isArranging && !control.isHeld && !control.actsOnPress && !timer.isRunning && !pointer.isActive && !scroll.isActive && !scroll.isLocked
    }

    private func hide(_ control: ArcControl) {
        guard control.isRemovable else { return }
        dragOrigins[control] = nil
        if selectedControl == control { selectedControl = nil }
        arrangement.hidden.insert(control)
    }

    private func startArranging() {
        selectedControl = arrangement.hidden.contains(arrangement.main) ? nil : arrangement.main
        isArranging = true
    }

    private var arrangeGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.8)
            .onEnded { _ in
                Haptics.shared.play(.command)
                startArranging()
            }
    }

    private func moveGesture(_ control: ArcControl, layout: ArcLayout, diameter: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.arcSpace))
            .onChanged { value in
                selectedControl = control
                // A tap only selects the button; wait for real travel before moving it
                guard dragOrigins[control] != nil || hypot(value.translation.width, value.translation.height) >= 6 else { return }
                let origin = dragOrigins[control] ?? position(of: control, in: layout, diameter: diameter)
                dragOrigins[control] = origin

                let target = CGPoint(x: origin.x + value.translation.width, y: origin.y + value.translation.height)
                arrangement.positions[control] = layout.normalized(clamped(target, diameter: diameter, in: layout))
            }
            .onEnded { _ in
                dragOrigins[control] = nil
                arrangement.save()
            }
    }

    private func finishArranging() {
        dragOrigins = [:]
        selectedControl = nil
        isArranging = false
        arrangement.save()
    }

    private func resetArrangement() {
        withAnimation(.spring(duration: 0.4)) {
            arrangement = ArcArrangement()
            selectedControl = arrangement.main
        }
    }
}

// MARK: - Arrange Header
/// Replaces the timer readout while buttons are being rearranged
struct ArrangeHeader: View {
    let alignTrailing: Bool
    @Binding var arrangement: ArcArrangement
    /// The button last touched; its size and role can be changed here
    let selected: ArcControl?
    let onReset: () -> Void
    let onDone: () -> Void

    private var hidden: [ArcControl] { ArcControl.allCases.filter(arrangement.hidden.contains) }

    var body: some View {
        VStack(alignment: alignTrailing ? .trailing : .leading, spacing: 6) {
            Text("Arrange Buttons")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)

            Text("Drag each button to where your thumb wants it. Tap one to resize it, or tap − to hide it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(alignTrailing ? .trailing : .leading)

            HStack(spacing: 10) {
                Button("Done", action: onDone)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(.white, in: Capsule())

                if arrangement.isCustomized {
                    Button("Reset", action: onReset)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
            .padding(.top, 8)

            if let selected {
                sizeControls(for: selected)
                    .padding(.top, 14)
            }

            if !hidden.isEmpty {
                // Hidden buttons wait here; tap one to put it back
                VStack(alignment: alignTrailing ? .trailing : .leading, spacing: 8) {
                    Text("Hidden")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    // Scrolls only if every button is hidden on a narrow phone
                    ViewThatFits(in: .horizontal) {
                        hiddenRow
                        ScrollView(.horizontal, showsIndicators: false) { hiddenRow }
                            .scrollClipDisabled()
                    }
                }
                .padding(.top, 14)
                .transition(.opacity)
            }
        }
    }

    private func sizeControls(for control: ArcControl) -> some View {
        VStack(alignment: alignTrailing ? .trailing : .leading, spacing: 8) {
            HStack(spacing: 10) {
                Label(control.label, systemImage: control.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                if control == arrangement.main {
                    Text("Main button")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TimerTint.onTrack)
                } else {
                    Button("Make Main") {
                        Haptics.shared.play(.command)
                        arrangement.setMain(control)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(TimerTint.onTrack, in: Capsule())
                }
            }

            Slider(value: Binding(
                get: { arrangement.size(of: control) },
                set: { arrangement.setSize($0, of: control) }
            ), in: ArcArrangement.sizeRange) {
                Text("Button Size")
            } minimumValueLabel: {
                Image(systemName: "circle.fill").font(.system(size: 8))
            } maximumValueLabel: {
                Image(systemName: "circle.fill").font(.system(size: 18))
            }
            .tint(TimerTint.onTrack)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 260)
        }
    }

    private var hiddenRow: some View {
        HStack(spacing: 10) {
            ForEach(hidden) { control in
                Button { arrangement.hidden.remove(control) } label: {
                    Image(systemName: control.systemImage)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1))
                        .overlay(alignment: .topLeading) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 18, height: 18)
                                .background(TimerTint.onTrack, in: Circle())
                                .offset(x: -3, y: -3)
                        }
                }
                .buttonStyle(ArcPressStyle())
                .accessibilityLabel("Add \(control.label)")
            }
        }
        .padding(4)
    }
}

// MARK: - Remove Badge
/// The minus on a wobbling button, like the Home Screen's
struct RemoveBadge: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 24, height: 24)
                .background(.white.opacity(0.94), in: Circle())
                // A bigger target than the badge looks
                .padding(8)
                .contentShape(Circle())
        }
        .buttonStyle(ArcPressStyle())
        .offset(x: -12, y: -12)
        .accessibilityLabel(label)
    }
}

// MARK: - Wobble
/// Home Screen-style jiggle for buttons that can be moved: each one rocks
/// about its center and shifts a little, clearly loose and ready to drag.
struct Wobble: ViewModifier {
    let active: Bool
    let seed: Double   // Offsets each button's phase so they don't move in unison

    private let degrees = 4.5
    private let drift: CGFloat = 1.4

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: !active)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            content
                .rotationEffect(.degrees(active ? sin(time * 24 + seed) * degrees : 0))
                .offset(x: active ? CGFloat(sin(time * 19 + seed * 1.7)) * drift : 0,
                        y: active ? CGFloat(cos(time * 21 + seed * 0.6)) * drift : 0)
        }
    }
}

// MARK: - Arc Button
struct ArcButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let diameter: CGFloat
    var prominent = false
    var tint: Color = .white
    /// Runs `action` on touch instead of when the finger lifts
    var actsOnPress = false
    let action: () -> Void

    // GestureState resets on cancellation too, so a press can't get stuck
    @GestureState private var isPressed = false
    @State private var hasActed = false

    var body: some View {
        if actsOnPress {
            face
                .modifier(ArcPressEffect(isPressed: isPressed))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isPressed) { _, state, _ in state = true }
                        .onChanged { _ in
                            guard !hasActed else { return }
                            hasActed = true
                            action()
                        }
                        .onEnded { _ in hasActed = false }
                )
                .onChange(of: isPressed) { _, pressed in
                    if !pressed { hasActed = false }
                }
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { action() }
        } else {
            Button(action: action) { face }
                .buttonStyle(ArcPressStyle())
                .accessibilityLabel(label)
        }
    }

    private var face: some View {
        Image(systemName: systemImage)
            .font(.system(size: diameter * (prominent ? 0.38 : 0.34), weight: prominent ? .regular : .medium))
            .foregroundStyle(prominent ? Color.black : tint)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: diameter, height: diameter)
            .background {
                if prominent {
                    Circle().fill(.white.opacity(0.94))
                } else {
                    Circle().fill(.ultraThinMaterial)
                }
            }
            .overlay(Circle().strokeBorder(.white.opacity(prominent ? 0 : 0.14), lineWidth: 1))
            .contentShape(Circle())
    }
}

struct ArcPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ArcPressEffect(isPressed: configuration.isPressed))
    }
}

struct ArcPressEffect: ViewModifier {
    let isPressed: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed ? 0.92 : 1.0)
            .opacity(isPressed ? 0.75 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isPressed)
    }
}

// MARK: - Pointer Button
/// Hold to move the Mac cursor, by pointing the phone or by sliding the thumb
/// from here across the screen (see `PointerMode`); tap to click.
struct PointerButton: View {
    @ObservedObject var pointer: PointerController
    let diameter: CGFloat
    var prominent = false

    @AppStorage(PointerMode.storageKey) private var mode: PointerMode = .aim

    // GestureState resets on cancellation too, so a hold can't get stuck on
    @GestureState private var isHeld = false

    var body: some View {
        Image(systemName: mode == .aim ? "cursorarrow.motionlines" : "hand.point.up.left")
            .font(.system(size: diameter * (prominent ? 0.38 : 0.34), weight: prominent ? .regular : .medium))
            .foregroundStyle(pointer.isActive || prominent ? Color.black : Color.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: diameter, height: diameter)
            .background {
                if pointer.isActive || prominent {
                    Circle().fill(.white.opacity(pointer.isActive ? 1 : 0.94))
                } else {
                    Circle().fill(.ultraThinMaterial)
                }
            }
            .overlay(Circle().strokeBorder(.white.opacity(prominent ? 0 : 0.14), lineWidth: 1))
            // The main button is already white, so a glow says it is held
            .shadow(color: .white.opacity(pointer.isActive ? 0.5 : 0), radius: 18)
            .scaleEffect(pointer.isActive ? 1.15 : 1.0)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isHeld) { _, state, _ in state = true }
                    // The drag keeps reporting after the thumb leaves the button
                    .onChanged { pointer.dragChanged(translation: $0.translation, time: $0.time) }
            )
            .onChange(of: isHeld) { _, held in
                if held { pointer.pressBegan() } else { pointer.pressEnded() }
            }
            .accessibilityLabel("Pointer")
            .accessibilityHint(mode == .aim
                               ? "Hold and point the phone to move the cursor. Tap to click."
                               : "Hold and slide across the screen to move the cursor. Tap to click.")
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Scroll Button
/// Hold and slide the thumb away from here to scroll what's under the Mac's
/// cursor. Double-tap to lock scrolling on (see `ScrollLockSurface`).
struct ScrollButton: View {
    @ObservedObject var scroll: ScrollController
    let diameter: CGFloat
    var prominent = false

    @GestureState private var isHeld = false

    var body: some View {
        Image(systemName: "arrow.up.and.down")
            .font(.system(size: diameter * (prominent ? 0.38 : 0.34), weight: prominent ? .regular : .medium))
            .foregroundStyle(scroll.isActive || prominent ? Color.black : Color.white)
            .frame(width: diameter, height: diameter)
            .background {
                if scroll.isActive || prominent {
                    Circle().fill(.white.opacity(scroll.isActive ? 1 : 0.94))
                } else {
                    Circle().fill(.ultraThinMaterial)
                }
            }
            .overlay(Circle().strokeBorder(.white.opacity(prominent ? 0 : 0.14), lineWidth: 1))
            // The main button is already white, so a glow says it is held
            .shadow(color: .white.opacity(scroll.isActive ? 0.5 : 0), radius: 18)
            .scaleEffect(scroll.isActive ? 1.15 : 1.0)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isHeld) { _, state, _ in state = true }
                    .onChanged { scroll.dragChanged(translation: $0.translation, time: $0.time) }
            )
            .onChange(of: isHeld) { _, held in
                if held { scroll.pressBegan() } else { scroll.pressEnded() }
            }
            .accessibilityLabel("Scroll")
            .accessibilityHint("Hold and slide to scroll what is under the cursor. Double-tap to lock scrolling.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Lock scrolling") { scroll.lock() }
    }
}

// MARK: - Screen Edge
/// The outline of the device's screen, for a view that fills it.
enum ScreenEdge {
    static var shape: AnyShape {
        if #available(iOS 26.0, *) {
            return AnyShape(ConcentricRectangle(corners: .concentric, isUniform: true))
        }
        return AnyShape(RoundedRectangle(cornerRadius: estimatedCornerRadius, style: .continuous))
    }

    /// iOS 18 doesn't tell the corner radius; the height of the status bar
    /// tells Home button, notch and Dynamic Island phones apart.
    private static var estimatedCornerRadius: CGFloat {
        let scene = UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene
        let top = scene?.windows.first?.safeAreaInsets.top ?? 0
        return top < 40 ? 0 : top < 51 ? 47 : 55
    }
}

// MARK: - Scroll Lock Surface
/// Covers the whole remote while scrolling is locked: a slide anywhere scrolls.
/// A double tap or a still long press puts the buttons back. The glowing edge
/// says the screen is in another mode, and the ring fills as a press unlocks it.
struct ScrollLockSurface: View {
    @ObservedObject var scroll: ScrollController

    @GestureState private var isHeld = false

    var body: some View {
        ZStack(alignment: .bottom) {
            // Clear enough that the timer stays readable
            Color.black.opacity(0.25)

            // Centered on the screen's edge, so only the inner half shows
            ScreenEdge.shape
                .stroke(TimerTint.onTrack.opacity(scroll.isActive ? 0.9 : 0.5), lineWidth: 8)
                .shadow(color: TimerTint.onTrack.opacity(scroll.isActive ? 0.8 : 0.4), radius: 12)

            VStack(spacing: 14) {
                Image(systemName: "arrow.up.and.down")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(.black)
                    .frame(width: 104, height: 104)
                    .background(TimerTint.onTrack, in: Circle())
                    .overlay {
                        Circle()
                            .trim(from: 0, to: scroll.isUnlocking ? 1 : 0)
                            .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(-10)
                            .animation(scroll.isUnlocking ? .linear(duration: ScrollController.unlockHold) : .easeOut(duration: 0.15),
                                       value: scroll.isUnlocking)
                    }

                Text("Scrolling is locked on")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Slide anywhere to scroll. Double-tap or hold to unlock.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 130)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isHeld) { _, state, _ in state = true }
                .onChanged { scroll.dragChanged(translation: $0.translation, time: $0.time) }
        )
        .onChange(of: isHeld) { _, held in
            if held { scroll.pressBegan() } else { scroll.pressEnded() }
        }
        // While it fades out, touches belong to the buttons again
        .allowsHitTesting(scroll.isLocked)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Unlock scrolling") { scroll.unlock() }
        .accessibilityAction { scroll.unlock() }
    }
}

// MARK: - Timer Arc
/// Time gauge on an arc concentric with the button rows, drawn like a watch's
/// chapter ring: a hairline track, one tick every three minutes, and a glowing head.
///
/// While the timer is stopped, sliding along the arc sets the limit. The bar
/// stays where it was set and drains as the talk counts down. With no limit
/// it sweeps once a minute instead.
struct TimerArc: View {
    let layout: ArcLayout
    @ObservedObject var timer: PresentationTimer
    /// Minutes being picked mid-drag (0 = no limit), nil when not dragging
    @Binding var pickingMinutes: Int?

    static let maxMinutes = 90
    /// A tick per minute would blur into a band; every fifth, longer one is a quarter hour
    private static let tickCount = maxMinutes / 3

    // Line weights step up by φ² from the hairline
    private let hairline: CGFloat = 1
    private var barWidth: CGFloat { hairline * pow(ArcLayout.phi, 2) }      // ≈ 2.6
    private var headDiameter: CGFloat { hairline * pow(ArcLayout.phi, 5) }  // ≈ 11

    var body: some View {
        let start = layout.timerStartDegrees
        let end = layout.timerEndDegrees
        let track = layout.arc(radius: layout.timerRadius, from: start, to: end)
        let picking = pickingMinutes != nil
        let grow: CGFloat = picking ? ArcLayout.phi : 1
        let glide: Animation? = picking ? nil : .linear(duration: fraction == 0 ? 0.2 : 1.0)

        ZStack {
            // Chapter ring
            ArcTicks(layout: layout, start: start, end: end, count: Self.tickCount, lit: 1)
                .stroke(.white.opacity(isOverTime ? 0 : 0.2), style: StrokeStyle(lineWidth: hairline, lineCap: .round))
            ArcTicks(layout: layout, start: start, end: end, count: Self.tickCount, lit: isOverTime ? 1 : fraction)
                .stroke(color, style: StrokeStyle(lineWidth: hairline * 1.5, lineCap: .round))
                .animation(glide, value: fraction)

            track.stroke(.white.opacity(0.13), lineWidth: hairline)

            // Remaining time, fading toward its tail
            track
                .trim(from: 0, to: fraction)
                .stroke(
                    LinearGradient(
                        colors: [color.opacity(0.15), color],
                        startPoint: unitPoint(layout.point(radius: layout.timerRadius, degrees: start)),
                        endPoint: unitPoint(layout.point(radius: layout.timerRadius, degrees: start + (end - start) * fraction))
                    ),
                    style: StrokeStyle(lineWidth: barWidth * grow, lineCap: .round)
                )
                .animation(glide, value: fraction)

            ArcHead(layout: layout, start: start, end: end, fraction: fraction, diameter: headDiameter * grow)
                .fill(.white)
                .shadow(color: color.opacity(0.9), radius: 6 * grow)
                .shadow(color: color.opacity(0.5), radius: 14 * grow)
                .animation(glide, value: fraction)

            if picking {
                minuteLabels(start: start, end: end)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: picking)
        // Generous touch band around the thin stroke
        .contentShape(track.strokedPath(StrokeStyle(lineWidth: 56, lineCap: .round)))
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    let minutes = minutes(at: value.location, start: start, end: end)
                    if minutes != pickingMinutes {
                        Haptics.shared.play(.tick)
                        pickingMinutes = minutes
                    }
                }
                .onEnded { value in
                    let minutes = minutes(at: value.location, start: start, end: end)
                    timer.config.totalDuration = minutes == 0 ? nil : TimeInterval(minutes * 60)
                    pickingMinutes = nil
                }
        )
        // Locked while running so a stray thumb can't change the limit mid-talk
        .allowsHitTesting(!timer.isRunning)
    }

    /// Scale shown only while sliding, so the resting arc stays quiet
    private func minuteLabels(start: Double, end: Double) -> some View {
        ForEach([30, 60, 90], id: \.self) { minute in
            let degrees = start + (end - start) * Double(minute) / Double(Self.maxMinutes)
            Text("\(minute)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .position(layout.point(radius: layout.timerRadius + 30, degrees: degrees))
        }
    }

    private func unitPoint(_ point: CGPoint) -> UnitPoint {
        UnitPoint(x: point.x / max(layout.size.width, 1), y: point.y / max(layout.size.height, 1))
    }

    private func minutes(at location: CGPoint, start: Double, end: Double) -> Int {
        let across = layout.hand == .right ? layout.pivot.x - location.x : location.x - layout.pivot.x
        let degrees = atan2(layout.pivot.y - location.y, across) * 180 / .pi
        let fraction = min(max((degrees - start) / (end - start), 0), 1)
        return Self.snapped(fraction * Double(Self.maxMinutes))
    }

    /// Every minute can be picked, but multiples of five, which most talks
    /// use, have a wider catch: at 90 minutes a single one is only ~5 pt long.
    static func snapped(_ minutes: Double) -> Int {
        let five = (minutes / 5).rounded() * 5
        return Int(abs(minutes - five) < 0.8 ? five : minutes.rounded())
    }

    private var fraction: Double {
        if let pickingMinutes { return Double(pickingMinutes) / Double(Self.maxMinutes) }
        // Same scale as the drag, so the bar rests exactly where it was set
        if let remaining = timer.remainingTime {
            return min(remaining / TimeInterval(Self.maxMinutes * 60), 1)
        }
        return timer.elapsedTime.truncatingRemainder(dividingBy: 60) / 60
    }

    private var isOverTime: Bool {
        guard pickingMinutes == nil, let total = timer.config.totalDuration else { return false }
        return timer.elapsedTime >= total
    }

    private var color: Color {
        if pickingMinutes != nil { return .white }
        guard let progress = timer.progress else { return .white }
        return TimerTint.color(progress: progress)
    }
}

// MARK: - Timer Tint
/// Soft tints rather than system signal colors: readable in a dark room
/// without glaring at the presenter. Shared by the arc and the readout.
enum TimerTint {
    static let onTrack = Color(red: 0.56, green: 0.93, blue: 0.80)   // Mint
    static let wrapUp = Color(red: 1.0, green: 0.82, blue: 0.48)     // Amber
    static let urgent = Color(red: 1.0, green: 0.62, blue: 0.36)     // Orange
    static let over = Color(red: 1.0, green: 0.42, blue: 0.40)       // Coral

    static func color(progress: Double) -> Color {
        if progress >= 1.0 { return over }
        if progress >= 0.9 { return urgent }
        if progress >= 0.75 { return wrapUp }
        return onTrack
    }
}

// MARK: - Arc Ticks
/// Marks just outside the track; every fifth is φ times longer.
/// `lit` draws only the marks up to that fraction of the arc.
struct ArcTicks: Shape {
    let layout: ArcLayout
    let start: Double
    let end: Double
    let count: Int
    var lit: Double

    var animatableData: Double {
        get { lit }
        set { lit = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let gap: CGFloat = 6
        let minor: CGFloat = 5
        let major = minor * ArcLayout.phi * ArcLayout.phi

        var path = Path()
        guard lit > 0 else { return path }
        for index in 0...count {
            let position = Double(index) / Double(count)
            guard position <= lit + 0.0001 else { break }
            let degrees = start + (end - start) * position
            let length = index % 5 == 0 ? major : minor
            path.move(to: layout.point(radius: layout.timerRadius + gap, degrees: degrees))
            path.addLine(to: layout.point(radius: layout.timerRadius + gap + length, degrees: degrees))
        }
        return path
    }
}

// MARK: - Arc Head
/// The dot at the leading end of the bar
struct ArcHead: Shape {
    let layout: ArcLayout
    let start: Double
    let end: Double
    var fraction: Double
    var diameter: CGFloat

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(fraction, diameter) }
        set { fraction = newValue.first; diameter = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let center = layout.point(radius: layout.timerRadius, degrees: start + (end - start) * fraction)
        return Path(ellipseIn: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2,
                                      width: diameter, height: diameter))
    }
}

// MARK: - Timer Readout
struct TimerReadout: View {
    @ObservedObject var timer: PresentationTimer
    let pointerActive: Bool
    var scrolling = false
    var typing = false
    /// A short confirmation that takes the caption's place for a moment
    var notice: LocalizedStringKey?
    /// Minutes being picked on the arc (0 = no limit), nil when not dragging
    let pickingMinutes: Int?
    let alignTrailing: Bool
    var timeSize: CGFloat = 72

    var body: some View {
        VStack(alignment: alignTrailing ? .trailing : .leading, spacing: 0) {
            // Updates on the minute, for the clock; the timer redraws it by itself
            TimelineView(.everyMinute) { _ in
                let text = showsClock ? Self.clock(.now) : timeText
                Text(text)
                    .font(.system(size: timeSize, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(showsClock ? .white.opacity(0.75) : timeColor)
                    .contentTransition(.numericText())
                    .animation(.default, value: text)
            }

            Text(caption)
                // Three golden steps below the time
                .font(.system(size: timeSize / pow(ArcLayout.phi, 3), weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .opacity(timer.isRunning || pointerActive || scrolling || typing || notice != nil || pickingMinutes != nil ? 1 : 0.6)
        .accessibilityElement(children: .combine)
    }

    /// With no limit and nothing timed yet, 00:00 would say nothing: show the time of day
    private var showsClock: Bool {
        pickingMinutes == nil && timer.config.totalDuration == nil && !timer.isRunning && timer.elapsedTime == 0
    }

    /// The time in the phone's 12- or 24-hour format, without AM or PM to fit the timer's space
    private static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
    }

    private var timeText: String {
        if let pickingMinutes { return String(format: "%02d:00", pickingMinutes) }
        guard let total = timer.config.totalDuration else { return timer.formattedTime }

        // With a limit set the readout counts down, then counts up the overrun
        let remaining = Int(total - timer.elapsedTime)
        let seconds = abs(remaining)
        return String(format: "%@%02d:%02d", remaining < 0 ? "+" : "", seconds / 60, seconds % 60)
    }

    private var caption: LocalizedStringKey {
        if let pickingMinutes { return pickingMinutes == 0 ? "No limit" : "Time limit" }
        if let notice { return notice }
        if pointerActive { return "Pointer active" }
        if scrolling { return "Scrolling" }
        if typing { return "Typing on computer" }
        if let total = timer.config.totalDuration {
            let limit = Int(total) / 60
            if timer.elapsedTime >= total { return "Over \(limit) min" }
            if timer.isRunning { return "Left of \(limit) min" }
            return timer.elapsedTime > 0 ? "Paused · \(limit) min" : "\(limit) min limit"
        }
        if timer.isRunning { return "Elapsed" }
        if timer.elapsedTime > 0 { return "Paused" }
        return "Slide the arc to set a limit"
    }

    private var timeColor: Color {
        if pickingMinutes != nil { return .white }
        if let total = timer.config.totalDuration {
            if timer.elapsedTime >= total { return TimerTint.over }
            if timer.elapsedTime >= total * 0.9 { return TimerTint.urgent }
        }
        return .white
    }
}

// MARK: - Preview
#Preview("Right hand") {
    ArcRemoteView(connectionManager: iPhoneConnectionManager(), timer: PresentationTimer())
        .background(Color.black)
        .preferredColorScheme(.dark)
}
