import SwiftUI

// MARK: - iPhone App Entry Point
@main
struct DeckApp: App {
    @StateObject private var connectionManager = iPhoneConnectionManager.shared
    @StateObject private var presentationTimer = PresentationTimer.shared
    @State private var subscriptionManager = SubscriptionManager()
    @AppStorage(iPhoneConnectionManager.onboardingCompletedKey) private var hasCompletedOnboarding = false

    /// Wired here rather than in a view: the watch and the Live Activity's
    /// buttons can launch Deck in the background, where no view appears.
    init() {
        // Clears what an earlier run left on the Lock Screen
        _ = LiveActivityManager.shared
        let connection = iPhoneConnectionManager.shared
        let timer = PresentationTimer.shared
        timer.onChange = { [weak connection] state in
            LiveActivityManager.shared.update(state)
            connection?.updateWatch()
        }
        connection.timerState = { [weak timer] in timer?.state }
        connection.onWatchTimer = { [weak timer] in timer?.receive($0) }
        LiveActivityAction.handler = { action in
            switch action {
            case .next: await connection.sendFromLockScreen(.nextSlide)
            case .previous: await connection.sendFromLockScreen(.previousSlide)
            case .toggleTimer: timer.toggle()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if hasCompletedOnboarding {
                    SubscriptionGateView(connectionManager: connectionManager, timer: presentationTimer)
                } else {
                    OnboardingView {
                        withAnimation { hasCompletedOnboarding = true }
                        // Starts discovery, which shows the Local Network prompt
                        // the last onboarding page just told them to Allow.
                        connectionManager.beginDiscovery()
                    }
                }
            }
            .environment(subscriptionManager)
            .preferredColorScheme(.dark)
        }
    }
}

// MARK: - Subscription Gate View
/// Gates the app behind subscription/trial status
struct SubscriptionGateView: View {
    @Environment(SubscriptionManager.self) private var subscriptionManager
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var connectionManager: iPhoneConnectionManager
    @ObservedObject var timer: PresentationTimer
    @State private var showPaywall = false

    var body: some View {
        Group {
            switch subscriptionManager.status {
            case .notDetermined:
                // Loading state
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)

            case .trial, .subscribed:
                // Full access
                ContentView(connectionManager: connectionManager, timer: timer)
                    .overlay(alignment: .top) {
                        if let days = subscriptionManager.trialDaysRemaining {
                            TrialBannerView(daysRemaining: days) {
                                showPaywall = true
                            }
                        }
                    }

            case .expired:
                // Paywall
                PaywallView()
            }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Refresh subscription status when app becomes active
            // Catches purchases made outside the app or subscription renewals
            if newPhase == .active {
                Task {
                    await subscriptionManager.updateSubscriptionStatus()
                }
                // Restart Mac discovery: recovers a browser that went stale in
                // the background or was started before the Local Network
                // permission alert was answered (first launch).
                connectionManager.handleAppBecameActive()
            }
        }
    }
}

// MARK: - Trial Banner View
/// Shows remaining trial days with upgrade prompt
struct TrialBannerView: View {
    let daysRemaining: Int
    let onUpgrade: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "clock.fill")
                .foregroundStyle(.orange)

            Text(daysRemaining == 1 ? "Trial: 1 day left" : "Trial: \(daysRemaining) days left")
                .font(.subheadline.weight(.medium))

            Spacer()

            Button("Upgrade") {
                onUpgrade()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.orange, in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

// MARK: - Main Content View
struct ContentView: View {
    @ObservedObject var connectionManager: iPhoneConnectionManager
    @ObservedObject var timer: PresentationTimer

    /// Debug builds can launch straight into the remote without a Mac
    /// (`-previewRemote`), for layout work in the simulator.
    private static var previewRemote: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewRemote")
        #else
        false
        #endif
    }

    var body: some View {
        ZStack {
            // Background gradient
            LinearGradient(
                colors: [Color.black, Color(white: 0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if connectionManager.isConnected || Self.previewRemote {
                ArcRemoteView(connectionManager: connectionManager, timer: timer)
            } else {
                ConnectionView(connectionManager: connectionManager)
            }
        }
    }
}

// MARK: - Connection View
/// The "get connected" screen. Shows a picture of where things stand
/// (iPhone ⟷ Mac), one plain-language headline, and exactly the next thing to
/// do. Troubleshooting appears on its own when something takes too long.
struct ConnectionView: View {
    @ObservedObject var connectionManager: iPhoneConnectionManager
    @ObservedObject private var receivers = SavedReceivers.shared
    @State private var showHelp = false
    @State private var showReceivers = ConnectionView.previewReceivers
    @State private var isConnectingSlow = false

    /// Debug builds can open straight into the list of USB receivers (`-previewReceivers`)
    private static var previewReceivers: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewReceivers")
        #else
        false
        #endif
    }

    private enum Phase: Equatable {
        case denied
        case searching
        case found
        case connecting(String)
        case failed(String)
    }

    private var phase: Phase {
        if let name = connectionManager.connectingMacName { return .connecting(name) }
        if let name = connectionManager.failedMacName { return .failed(name) }
        // Bluetooth can still find the Mac when Local Network access is off.
        if !connectionManager.availableMacs.isEmpty { return .found }
        if connectionManager.localNetworkDenied { return .denied }
        return .searching
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack {
                Image("DeckLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)
                Text("Deck")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    showHelp = true
                } label: {
                    Label("Help", systemImage: "questionmark.circle")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)

            ScrollView {
                VStack(spacing: 28) {
                    DevicePairIllustration(state: illustrationState, receiver: illustratedReceiver.map(connectionManager.kind(of:)) ?? .mac,
                                            receiverName: illustratedReceiver)
                        .padding(.top, 32)

                    VStack(spacing: 10) {
                        Text(headline)
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        Text(subheadline)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 8)
                    .animation(.easeInOut(duration: 0.2), value: phase)

                    actionArea

                    if showsReceiversLink {
                        Button { showReceivers = true } label: {
                            Label("USB Receivers", systemImage: "cable.connector")
                                .font(.subheadline.weight(.medium))
                                .padding(8)
                        }
                        .foregroundStyle(.blue)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .sheet(isPresented: $showHelp) {
            HelpSheet(connectionManager: connectionManager)
        }
        .sheet(isPresented: $showReceivers) {
            NavigationStack {
                ReceiversView(connectionManager: connectionManager)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showReceivers = false }
                        }
                    }
            }
        }
        // If connecting stalls, nudge the user toward the usual culprit (the Mac).
        .task(id: connectionManager.connectingMacName) {
            isConnectingSlow = false
            guard connectionManager.connectingMacName != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { withAnimation { isConnectingSlow = true } }
        }
    }

    // MARK: Copy

    private var illustrationState: DevicePairIllustration.LinkState {
        switch phase {
        case .denied, .failed: return .failed
        case .searching, .found: return .searching
        case .connecting: return .connecting
        }
    }

    /// The receiver in question, or nil (shown as a Mac) while there is none or a choice.
    private var illustratedReceiver: String? {
        switch phase {
        case .connecting(let name), .failed(let name): return name
        case .found where connectionManager.availableMacs.count == 1: return connectionManager.availableMacs[0].displayName
        default: return nil
        }
    }

    /// Receivers used before can be changed while they're out of range too
    private var showsReceiversLink: Bool {
        if case .connecting = phase { return false }
        return !receivers.nicknames.isEmpty || connectionManager.availableMacs.contains { $0.kind == .usb }
    }

    private var headline: LocalizedStringKey {
        switch phase {
        case .denied: return "Deck can't look for devices"
        case .searching: return "Looking for devices…"
        case .found: return "Tap a device to connect"
        case .connecting(let name): return "Connecting to \(receivers.title(for: name))…"
        case .failed: return "Couldn't connect"
        }
    }

    private var subheadline: LocalizedStringKey {
        switch phase {
        case .denied:
            return "Your iPhone is blocking Deck from your Wi-Fi network. It's a quick fix in Settings."
        case .searching:
            return connectionManager.isSearchTakingLong
                ? "This is taking longer than usual. Check these things:"
                : "Open Deck on your computer, or plug in a Deck USB receiver."
        case .found:
            return "We found these devices nearby."
        case .connecting:
            return "This usually takes a few seconds."
        case .failed(let name):
            return "\(receivers.title(for: name)) didn't answer. This is usually easy to fix:"
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actionArea: some View {
        switch phase {
        case .denied:
            LocalNetworkDeniedCard()

        case .searching:
            if connectionManager.isSearchTakingLong {
                ChecklistCard(items: Self.searchChecklist)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                ProgressView()
                    .tint(.white)
                    .padding(.vertical, 8)
                NoMacAppLink()
            }

        case .found:
            VStack(spacing: 12) {
                ForEach(Array(connectionManager.availableMacs.enumerated()), id: \.element.displayName) { index, mac in
                    MacRow(receiverName: mac.displayName, name: receivers.title(for: mac.displayName), detail: receivers.title(for: mac.displayName) == mac.displayName ? nil : mac.displayName,
                           kind: mac.kind, viaBluetooth: !mac.onWiFi, isSuggested: index == 0) {
                        connectionManager.connectTo(mac)
                    }
                }
            }

        case .connecting:
            VStack(spacing: 16) {
                ProgressView()
                    .tint(.white)
                if isConnectingSlow {
                    ChecklistCard(items: Self.connectingChecklist)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                Button("Cancel") {
                    connectionManager.cancelConnecting()
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            }

        case .failed:
            VStack(spacing: 16) {
                ChecklistCard(items: Self.connectingChecklist)
                PrimaryButton(title: "Try Again", systemImage: "arrow.clockwise") {
                    connectionManager.retryFailedConnection()
                }
            }
        }
    }

    // MARK: Checklists

    private static let searchChecklist: [ChecklistCard.Item] = [
        .init(icon: "macbook", title: "Deck is open on your Mac",
              detail: "Look for the Deck icon at the top-right of your Mac's screen. If it's not there, open Deck from Applications."),
        .init(icon: "wifi", title: "Same Wi-Fi on both",
              detail: "Put your iPhone and Mac on the same Wi-Fi. Hotel or guest Wi-Fi can block devices — turn on Bluetooth on both and Deck connects without Wi-Fi."),
        .init(icon: "lock.shield", title: "Turn off VPN",
              detail: "A VPN on either device can hide them from each other."),
        .init(icon: "arrow.down.circle", title: "Don't have Deck on your Mac?",
              detail: "Download it free from \(DeckLinks.macDownloadDisplay).")
    ]

    private static let connectingChecklist: [ChecklistCard.Item] = [
        .init(icon: "macbook", title: "Look at your Mac",
              detail: "If your Mac asks to let Deck find devices on your network, click Allow."),
        .init(icon: "gearshape", title: "Allow Local Network on the Mac",
              detail: "On your Mac: System Settings → Privacy & Security → Local Network → turn on Deck."),
        .init(icon: "arrow.clockwise", title: "Restart Deck on your Mac",
              detail: "Click the Deck icon at the top of your Mac's screen, choose Quit, then open Deck again.")
    ]
}

// MARK: - Connection Building Blocks

/// One tappable Mac. The first one gets a gentle pulse so it's obvious what to tap.
private struct MacRow: View {
    let receiverName: String
    let name: String
    /// The receiver's own name, when `name` is the user's
    var detail: String?
    let kind: ReceiverKind
    /// True when only Bluetooth can reach this Mac (no shared Wi-Fi).
    var viaBluetooth = false
    let isSuggested: Bool
    let action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ReceiverIcon(kind: kind, size: 32, name: receiverName)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.body.weight(.semibold))
                    Group {
                        if let detail {
                            Text(verbatim: detail)
                        } else {
                            Text(viaBluetooth ? "Tap to connect over Bluetooth" : "Tap to connect")
                        }
                    }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(Color.blue.opacity(isSuggested ? (pulse ? 0.9 : 0.3) : 0.1), lineWidth: 2)
            )
        }
        .buttonStyle(GlassButtonStyle())
        .onAppear {
            guard isSuggested else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

/// A short list of "check this" items, each with an icon and one sentence.
struct ChecklistCard: View {
    struct Item: Identifiable {
        let id = UUID()
        let icon: String
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
    }

    let items: [Item]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(items) { item in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: item.icon)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.blue)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text(item.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.08)))
    }
}

/// Small "I don't have it on my Mac yet" escape hatch shown while searching.
private struct NoMacAppLink: View {
    var body: some View {
        ShareLink(item: DeckLinks.macDownload) {
            Label("Don't have Deck on your Mac yet?", systemImage: "arrow.down.circle")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.blue)
        }
        .padding(.top, 8)
    }
}

struct PrimaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(GlassButtonStyle())
    }
}

// MARK: - Local Network Denied Card
/// Shown when iOS has denied Local Network access, which makes Mac discovery
/// impossible. Walks the user through the exact switch to flip.
struct LocalNetworkDeniedCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HintRow(icon: "1.circle.fill", tint: .orange, text: "Tap **Open Settings** below.")
            HintRow(icon: "2.circle.fill", tint: .orange, text: "Turn on the **Local Network** switch.")
            HintRow(icon: "3.circle.fill", tint: .orange, text: "Come back to Deck. It will find your Mac automatically.")

            PrimaryButton(title: "Open Settings", systemImage: "gearshape") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .padding(.top, 4)
        }
        .padding(18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.orange.opacity(0.4), lineWidth: 1))
    }
}

// MARK: - Help Sheet
/// Plain-language setup help. Technical diagnostics live at the very bottom,
/// for when someone is talking to support.
struct HelpSheet: View {
    @ObservedObject var connectionManager: iPhoneConnectionManager
    @Environment(\.dismiss) private var dismiss
    @State private var showDiagnostics = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HelpStep(number: 1, title: "Install Deck on your Mac",
                             detail: "It's free. Download it on your Mac from \(DeckLinks.macDownloadDisplay).")
                    HelpStep(number: 2, title: "Open Deck on your Mac",
                             detail: "A small Deck icon appears at the top-right of your Mac's screen. Click it — it should say it's waiting for your iPhone.")
                    HelpStep(number: 3, title: "Allow Deck to change slides",
                             detail: "The first time, your Mac asks you to allow Deck in Accessibility settings. Turn on the switch next to Deck.")
                    HelpStep(number: 4, title: "Connect from your iPhone",
                             detail: "Keep both on the same Wi-Fi, open Deck on your iPhone, and tap your Mac's name.")
                } header: {
                    Text("Setting up")
                }

                Section {
                    ShareLink(item: DeckLinks.macDownload) {
                        Label("Send Mac Download Link", systemImage: "square.and.arrow.up")
                    }
                }

                Section {
                    HelpTip(icon: "wifi.exclamationmark", title: "On hotel, school or office Wi-Fi?",
                            detail: "These networks often block devices from seeing each other. Turn on Bluetooth on both your iPhone and Mac and Deck connects without Wi-Fi. Or turn on Personal Hotspot on your iPhone and join it from your Mac.")
                    HelpTip(icon: "lock.shield", title: "Using a VPN?",
                            detail: "Turn it off on both devices while presenting.")
                    HelpTip(icon: "hand.raised", title: "Slides don't change?",
                            detail: "On your Mac, click the Deck icon at the top of the screen. If it shows a warning, click it and follow the steps. Then click on your slideshow window once so it's in front.")
                } header: {
                    Text("Common problems")
                }

                Section {
                    Button {
                        showDiagnostics = true
                    } label: {
                        Label("Connection Diagnostics", systemImage: "stethoscope")
                    }
                } footer: {
                    Text("Technical details to share if you contact support.")
                }
            }
            .navigationTitle("Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showDiagnostics) {
                ConnectionDebugView(connectionManager: connectionManager)
            }
        }
    }
}

private struct HelpStep: View {
    let number: Int
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.black)
                .frame(width: 26, height: 26)
                .background(.white, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct HelpTip: View {
    let icon: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .foregroundStyle(.orange)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - First-Use Remote Tips
/// Shown once, the first time someone connects, so they know which button
/// does what before they're in front of an audience.
struct RemoteTipsOverlay: View {
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.75)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 18) {
                Label("You're connected!", systemImage: "checkmark.circle.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.green)

                HintRow(icon: "play.rectangle", tint: .white,
                        text: "On your Mac, start your slideshow and click on it once so it's in front.")
                HintRow(icon: "cursorarrow.motionlines", tint: .white,
                        text: "**Hold** the big white button and aim your iPhone to move the cursor. Tap it to click.")
                HintRow(icon: "chevron.right", tint: .white,
                        text: "Tap the **arrows** on either side of it to change slides.")
                HintRow(icon: "arrow.up.and.down", tint: .white,
                        text: "**Hold** the scroll button and slide to scroll. **Double-tap** it to scroll with the whole screen.")
                HintRow(icon: "hand.draw", tint: .white,
                        text: "**Touch and hold** any other button to move, resize or hide buttons, or to pick a different main button.")
                HintRow(icon: "timer", tint: .white,
                        text: "Press **▶︎** on the timer to track your talk. Your iPhone will gently buzz to keep you on time.")
                HintRow(icon: "applewatch", tint: .white,
                        text: "Have an Apple Watch? Open Deck on it to change slides from your wrist.")

                PrimaryButton(title: "Got It", action: onDismiss)
                    .padding(.top, 4)
            }
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
            .padding(.horizontal, 20)
        }
        .transition(.opacity)
    }
}

// MARK: - Glass Button Style
struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Status Bar
struct StatusBarView: View {
    /// nil when the Mac's name isn't known
    let macName: String?
    let onDisconnect: () -> Void

    private var title: LocalizedStringKey {
        if let macName { return "Controlling \(macName)" }
        return "Connected"
    }

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(.green)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Disconnect", action: onDisconnect)
                .font(.subheadline)
                .foregroundStyle(.red.opacity(0.8))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

// MARK: - Remote Settings View
/// A titled slider with its current value on the right
private struct TimerSlider: View {
    let title: LocalizedStringKey
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: label)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: $value, in: range, step: step) { Text(title) }
                .accessibilityValue(Text(verbatim: label))
        }
    }
}

struct RemoteSettingsView: View {
    let connectionManager: iPhoneConnectionManager
    @ObservedObject var timer: PresentationTimer
    @Binding var arrangement: ArcArrangement
    /// Called when the user asks to arrange the buttons, just before the sheet closes
    let onCustomize: () -> Void
    @AppStorage(ArcRemoteView.keepScreenOnKey) private var keepScreenOn = true
    @AppStorage(Handedness.storageKey) private var hand: Handedness = .right
    @AppStorage(PointerController.sensitivityKey) private var pointerSensitivity = 1.0
    @AppStorage(PointerController.spotlightKey) private var pointerSpotlight = true
    @AppStorage(PointerController.snapKey) private var pointerSnap = true
    @AppStorage(SnapStrength.storageKey) private var snapStrength: SnapStrength = .medium
    @AppStorage(PointerMode.storageKey) private var pointerMode: PointerMode = .aim
    @AppStorage(ArcRemoteView.nextClicksKey) private var nextClicks = false
    @AppStorage(HapticStrength.controlsKey) private var controlHaptics: HapticStrength = .medium
    @AppStorage(HapticStrength.snapKey) private var snapHaptics: HapticStrength = .medium
    @Environment(\.dismiss) var dismiss

    private var pointerFooter: Text {
        let use: LocalizedStringKey = pointerMode == .aim
            ? "Hold the pointer button and aim the phone to move the cursor. Tap it to click."
            : "Hold the pointer button and slide your thumb across the screen to move the cursor, like a trackpad. Tap it to click."
        return Text(use)
            + Text(verbatim: " ")
            + Text("Spotlight dims the screen around the cursor while you hold. Snap to Buttons pulls the cursor onto nearby buttons and links. Keep moving to pull away. A stronger snap reaches farther and holds longer.")
            + Text(verbatim: "\n\n")
            + Text("With a Deck USB receiver, Spotlight, Snap to Buttons and the snap haptic don’t work.")
    }

    /// Position on the interval slider, whose stops aren't evenly spaced in time
    private var intervalIndex: Binding<Double> {
        Binding {
            Double(TimerConfig.intervals.lastIndex { $0 <= timer.config.vibrationInterval } ?? 0)
        } set: {
            let interval = TimerConfig.intervals[Int($0.rounded())]
            if timer.config.vibrationInterval != interval { timer.config.vibrationInterval = interval }
        }
    }

    /// Seconds, zero for no limit
    private var duration: Binding<Double> {
        Binding {
            timer.config.totalDuration ?? 0
        } set: {
            let total = $0 < TimerConfig.durationStep ? nil : $0.rounded()
            if timer.config.totalDuration != total { timer.config.totalDuration = total }
        }
    }

    var body: some View {
        NavigationView {
            List {
                // Handedness
                Section {
                    Picker("Holding Hand", selection: $hand) {
                        ForEach(Handedness.allCases) { hand in
                            Text(hand.label).tag(hand)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Holding Hand")
                } footer: {
                    Text("Controls arc around the thumb of the hand holding the phone")
                }

                // Main button and layout
                Section {
                    Picker("Main Button", selection: Binding(
                        get: { arrangement.main },
                        set: { arrangement.setMain($0) }
                    )) {
                        ForEach(ArcControl.allCases) { control in
                            Label(control.label, systemImage: control.systemImage).tag(control)
                        }
                    }
                    Button {
                        onCustomize()
                        dismiss()
                    } label: {
                        Label("Customize Buttons", systemImage: "hand.draw")
                    }
                } header: {
                    Text("Buttons")
                } footer: {
                    Text("The main button is the largest one, in the middle under your thumb. Customize Buttons lets you move, resize and hide each button.")
                }

                // Next button behavior
                Section {
                    Toggle("Next Button Left-Clicks", isOn: $nextClicks)
                } header: {
                    Text("Next Button")
                } footer: {
                    Text("Sends a left click at the computer's cursor instead of the right arrow key. Use it for slides or apps that advance on click.")
                }

                // Pointer
                Section {
                    Picker("Pointer Mode", selection: $pointerMode) {
                        ForEach(PointerMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Spotlight", isOn: $pointerSpotlight)
                    Toggle("Snap to Buttons", isOn: $pointerSnap)
                    if pointerSnap {
                        Picker("Snap Strength", selection: $snapStrength) {
                            ForEach(SnapStrength.allCases) { strength in
                                Text(strength.label).tag(strength)
                            }
                        }
                    }
                    Slider(value: $pointerSensitivity, in: 0.4...2.5) {
                        Text("Pointer Speed")
                    } minimumValueLabel: {
                        Image(systemName: "tortoise")
                    } maximumValueLabel: {
                        Image(systemName: "hare")
                    }
                } header: {
                    Text("Pointer")
                } footer: {
                    pointerFooter
                }

                // Haptic strength
                Section {
                    Picker("Controls", selection: $controlHaptics) {
                        ForEach(HapticStrength.allCases) { strength in
                            Text(strength.label).tag(strength)
                        }
                    }
                    .onChange(of: controlHaptics) { _, strength in
                        Haptics.shared.play(.command, strength: strength)
                    }
                    Picker("Snap to Buttons", selection: $snapHaptics) {
                        ForEach(HapticStrength.allCases) { strength in
                            Text(strength.label).tag(strength)
                        }
                    }
                    .onChange(of: snapHaptics) { _, strength in
                        Haptics.shared.play(.snap, strength: strength)
                    }
                } header: {
                    Text("Haptics")
                } footer: {
                    Text("Choose how strong taps feel for buttons, keys and pointer gestures. Adjust the tap when the cursor snaps to a button or link separately. These settings leave timer alerts unchanged.")
                }

                // Keyboard bar
                Section {
                    NavigationLink {
                        StripKeyEditor()
                    } label: {
                        Label("Keyboard Bar", systemImage: "keyboard")
                    }
                } header: {
                    Text("Keyboard")
                } footer: {
                    Text("Choose the keys in the strip above the iPhone keyboard and their order.")
                }

                // USB receivers
                Section {
                    NavigationLink {
                        ReceiversView(connectionManager: connectionManager)
                    } label: {
                        Label("USB Receivers", systemImage: "cable.connector")
                    }
                } footer: {
                    Text("Name your Deck USB receivers, so you can tell them apart.")
                }

                // Screen and vibration toggles
                Section {
                    Toggle("Keep Screen On", isOn: $keepScreenOn)
                    Toggle("Haptic Alerts", isOn: $timer.config.isEnabled)
                } header: {
                    Text("Timer")
                } footer: {
                    Text("Keep Screen On stops your iPhone from locking while the remote is open. If it locks, haptic alerts wait and your Mac may disconnect. Haptic Alerts buzz at intervals during your presentation.")
                }

                // Interval and duration
                Section {
                    TimerSlider(title: "Interval", label: TimerConfig.label(timer.config.vibrationInterval),
                                value: intervalIndex, range: 0...Double(TimerConfig.intervals.count - 1), step: 1)
                    TimerSlider(title: "Duration", label: TimerConfig.label(timer.config.totalDuration),
                                value: duration, range: 0...TimeInterval(TimerArc.maxMinutes * 60), step: TimerConfig.durationStep)
                } footer: {
                    Text("Set total duration for progress tracking and overtime alerts")
                }

                // Test
                Section {
                    Button {
                        timer.testVibration()
                    } label: {
                        Label("Test Haptic", systemImage: "waveform")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Preview
#Preview {
    ContentView(connectionManager: iPhoneConnectionManager(), timer: PresentationTimer())
}
