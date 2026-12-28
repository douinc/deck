# Architecture

Two phone apps control two desktop receivers directly. Bluetooth LE works across all four pairings. iPhone also uses MultipeerConnectivity with Mac. Apple Watch relays through the paired iPhone.

## System overview

```mermaid
flowchart TB
    subgraph Watch["Apple Watch: DeckWatch"]
        WUI[ContentView / SettingsView]
        GM[GestureManager<br/>CoreMotion]
        WCM[WatchConnectionManager]
    end

    subgraph iPhone["iPhone: Deck"]
        Remote[ArcRemoteView]
        PC[PointerController<br/>CoreMotion]
        Timer[PresentationTimer]
        ICM[iPhoneConnectionManager]
        Sub[SubscriptionManager]
        LA[LiveActivityManager]
    end

    subgraph Mac["Mac: Deck"]
        MCM[MacConnectionManager]
        KS[KeystrokeService]
        PS[PointerService]
        SO[SpotlightOverlay]
        Snap[PointerSnapService]
        Perm[PermissionService]
    end

    Android[Android · ArcRemoteScreen] --> Central[BleCentral]
    Central -->|BLE| MCM
    Central -->|BLE| Win[Windows GATT server]
    ICM -->|BLE| Win
    Win -->|SendInput| PCApp[Active Windows app]
    PS --> Snap
    App[Frontmost app<br/>Keynote / PowerPoint / Google Slides]

    WUI --> WCM
    GM --> WCM
    WCM -->|WCSession.sendMessage| ICM
    Remote --> ICM
    Remote --> PC
    Remote --> Timer
    PC --> ICM
    Timer --> LA
    ICM <-->|MCSession or BLE| MCM
    MCM --> KS
    MCM --> PS
    PS --> SO
    Perm --> KS
    Perm --> PS
    KS -->|CGEvent keys| App
    PS -->|CGEvent mouse| App
```

## Bluetooth across platforms

The phone scans as a central and the desktop advertises as a peripheral. See [[Protocol]] for UUIDs, write types, packet sizes and message formats.

- **Android** uses Jetpack Compose. `ArcRemoteScreen` collects input, `PointerController` and `KeyboardController` translate gestures and text into messages, and `ConnectionManager` manages the link through `BleCentral`.
- **Windows** runs a Rust tray app. The Bluetooth thread hosts the GATT service. Input is processed in order on a separate thread. The receiver maps shortcuts in `keymap.rs` and injects events with `SendInput` in `win/input.rs`. Windows implements Spotlight in `win/spotlight.rs`. For Snap to Buttons, a separate COM thread in `win/targets.rs` caches foreground controls from UI Automation. The input worker eases the cursor toward them using `snap.rs` and asks the Bluetooth worker to notify only the originating device.

## iPhone and Mac discovery

Both sides use the service type `clickerremote` (`_clickerremote._tcp` and `_clickerremote._udp` in each Info.plist).

- **Mac** advertises with `MCNearbyServiceAdvertiser` and accepts every invitation.
- **iPhone** browses with `MCNearbyServiceBrowser` and invites the Mac the user taps, with a 15-second timeout.
- Sessions use `encryptionPreference: .optional`.
- Each device persists one `MCPeerID` in UserDefaults (`RemoteServiceConfig.persistentPeerID`). A fresh peer ID with the same name counts as a different peer and produces phantom duplicates.

```mermaid
sequenceDiagram
    participant iPhone
    participant Mac
    participant App as Frontmost app

    Note over Mac: Launch
    Mac->>Mac: Start advertising (not gated on Accessibility or onboarding)
    Note over iPhone: Onboarding finished
    iPhone->>iPhone: Start browsing (triggers the Local Network prompt)
    iPhone->>Mac: Found peer, user taps it, invitation
    Mac->>iPhone: Accept
    Note over iPhone,Mac: MCSession connected, Live Activity starts

    loop Every 3 seconds
        iPhone->>Mac: keepalive
        Mac->>iPhone: keepalive_ack
    end

    iPhone->>Mac: next
    Mac->>App: Right arrow key
    iPhone->>Mac: ptr:m:4.2,-1.0 (reliable, up to 100 Hz)
    Mac->>App: Mouse moved
```

### Keeping the link healthy

MultipeerConnectivity can report `.connected` long after the path is dead, and Bonjour state goes stale across sleep, backgrounding and permission prompts. Deck handles each case explicitly:

| Mechanism | Where | Behavior |
|-----------|-------|----------|
| Keepalive | iPhone | Sends `keepalive` every 3 s; the Mac answers `keepalive_ack` |
| Watchdog | Both | No inbound packet for 15 s tears the session down for a clean reconnect |
| Auto-reconnect | iPhone | Reconnects to the last Mac by name with backoff of 1, 2, 4, 8 s plus jitter. An explicit Disconnect clears it. |
| Invite guard | iPhone | Prevents overlapping invitations to the same Mac |
| Browser refresh | iPhone | Recreates the browser every 12 s while no Mac is visible, and whenever the app becomes active |
| Wake restart | Mac | Restarts the advertiser on `NSWorkspace.didWakeNotification` |
| Pause | Mac | "Pause Deck" stops advertising and is never undone automatically |

### Local Network permission

MultipeerConnectivity gives no signal when Local Network access is denied; discovery simply finds nothing. `LocalNetworkPermissionMonitor` (in `Shared/`) runs a Bonjour `NWBrowser` for the same service type and watches for `kDNSServiceErr_PolicyDenied` (-65570). It can only detect a denial, never confirm a grant.

- On iPhone a denial shows the "Deck can't look for your Mac" card with a button to Settings.
- On Mac (macOS 15+) a denial shows a "Fix" item in the menu and a warning in the setup guide.

The iPhone delays browsing until onboarding ends so the system prompt appears right after the page that explains it.

### Bluetooth fallback

Hotel, school and guest Wi‑Fi often let Bonjour find the Mac but block the connection, and some venues have no usable Wi‑Fi at all. For those cases the Mac also publishes a Bluetooth LE service and the iPhone falls back to it. It carries exactly the same wire strings as the `MCSession` data channel.

| Piece | Where | Role |
|-------|-------|------|
| `BluetoothServiceConfig` | `Shared/BluetoothConfig.swift` | Service and characteristic UUIDs |
| `BluetoothPeripheralTransport` | Mac | Peripheral. Advertises the service whenever the Mac is advertising over MultipeerConnectivity |
| `BluetoothCentralTransport` | iPhone | Central. Scans, reads each Mac's name, connects on request |

The service has three characteristics:

| Characteristic | Direction | Use |
|----------------|-----------|-----|
| Command | iPhone → Mac | Write with response for commands, clicks, keyboard messages and keepalives; write without response for pointer moves |
| Ack | Mac → iPhone (notify) | `keepalive_ack`. Subscribing to it is what makes the iPhone count as connected on the Mac |
| Name | read | The Mac's display name, the same string as its MultipeerConnectivity peer name |

How the two transports fit together:

- **One list.** A BLE advertisement only has room for a few characters of name, so the iPhone connects briefly to read the Name characteristic. Macs are then merged by name, and a Mac seen on both transports is one row.
- **Wi‑Fi first.** Tapping a Mac sends a MultipeerConnectivity invitation if Wi‑Fi can see it. If that hasn't connected after 5 s and the Mac is in Bluetooth range, the iPhone connects over Bluetooth instead. A failed invitation also falls back to Bluetooth.
- **No upgrade mid-session.** A Bluetooth link is kept until it drops; reconnects try Wi‑Fi first again.
- **Permission on demand.** The iPhone scans without asking only if Bluetooth is already allowed. Otherwise it waits until Wi‑Fi discovery has found nothing for 5 s, Local Network access is denied, or an invitation fails, and only then triggers the prompt. The Mac asks at launch, because it has to advertise.
- **Hello.** A peripheral can't see a central's name, so the iPhone's first write is `hello:<name>`, which the Mac shows in its menu as "<name> (Bluetooth)".
- **Pointer.** BLE can't carry 60 writes a second. Moves, and scrolls separately, are summed on the iPhone and written whenever `canSendWriteWithoutResponse` allows, so the cursor is a little less smooth but never lags behind.
- **Keyboard.** The Mac doesn't reassemble long writes, so `KeyboardMessage.split(maxBytes:)` cuts a long edit (a dictated sentence) into packets of at most `maximumWriteValueLength(for: .withoutResponse)` bytes, between characters.
- **Health.** The same 3 s keepalive and 15 s watchdog apply. The Mac drops a central that has been silent for 15 s and re-adds it on its next write.

The iPhone app has no Bluetooth background mode, so like the Wi‑Fi link this only works while Deck is in the foreground.

## Wire protocol

Commands, pointer events and keyboard edits are UTF-8 strings. Each message travels in one Bluetooth write or one `MCSession` packet. The tables below describe the Swift implementation in `Shared/RemoteCommand.swift`. See [[Protocol]] for differences between receivers.

### Commands

The raw value of a `RemoteCommand`, sent `.reliable`:

| String | Case | Mac action |
|--------|------|------------|
| `next` | `nextSlide` | Right arrow (key code 124) |
| `previous` | `previousSlide` | Left arrow (123) |
| `start` | `startPresentation` | Return (36) |
| `end` | `endPresentation` | Escape (53) |
| `black` | `blackScreen` | B (11) |
| `keepalive` | `keepalive` | None; replies `keepalive_ack` |
| `keepalive_ack` | `keepaliveAck` | None |

The current remote only sends `next`, `previous` and `keepalive`. `start`, `end` and `black` are understood by the Mac but have no button.

### Pointer messages

`ptr:`-prefixed strings, parsed by `PointerMessage`:

| String | Meaning | Delivery |
|--------|---------|----------|
| `ptr:m:<dx>,<dy>` | Relative cursor motion in points, y growing downward | `.reliable`. With `.unreliable` the cursor froze on Personal Hotspot and client-isolated networks |
| `ptr:click` | Left click at the cursor | `.reliable` |
| `ptr:rclick` | Right click at the cursor | `.reliable` |
| `ptr:sc:<dx>,<dy>` | Scroll so the content under the cursor moves by this many points, y growing downward | `.reliable` |
| `ptr:spot:1` / `ptr:spot:0` | Spotlight on / off | `.reliable` |
| `ptr:snap:1` / `ptr:snap:0` | Snap to Buttons on / off, sent as each hold begins | `.reliable` |
| `ptr:pull:<light\|medium\|strong>` | Snap strength, sent just before `ptr:snap:1` | `.reliable` |

A Mac build that predates the pointer fails to decode these as a `RemoteCommand` and drops them, so a new iPhone build still works with an old Mac, minus the pointer.

### Keyboard messages

`kbd:`-prefixed strings, parsed by `KeyboardMessage`. All are sent `.reliable`, in order, and are never logged.

| String | Meaning |
|--------|---------|
| `kbd:s:1` / `kbd:s:0` | The iPhone keyboard opened / closed |
| `kbd:e:<n>:<text>` | Backspace `n` times, then type `text`. The text may contain colons |
| `kbd:k:<modifiers><key>` | One key press. Keys: `return`, `tab`, `escape`, `delete`, `left`, `right`, `up`, `down`, and since 2.3.0 `fwddelete`, `home`, `end`, `pageup`, `pagedown` |
| `kbd:c:<modifiers><character>` | Modifiers + a character, such as `kbd:c:ctrl+c`. A bare character means ⌘: `kbd:c:a` is ⌘A |

`<modifiers>` is any of `ctrl+`, `opt+`, `shift+`, `cmd+`, written in that order and read in any order: `kbd:k:shift+cmd+left`. A message that uses only ⌘ is byte for byte what 2.2.0 sent, so it still reaches a 2.2.0 Mac. That Mac fails to parse the other modifiers and the newer keys and drops those messages.

An older Mac build drops all of these the same way it drops pointer messages.

Neither transport guarantees encryption (`MCSession` uses `.optional`; the Bluetooth characteristic is plain `.writeable`), so typed text should be treated as readable by someone on the same network or in radio range. The user guide says not to type passwords.

## iPhone app

### View hierarchy

```mermaid
graph TD
    App[DeckApp] -->|First launch| Onboarding[OnboardingView]
    App --> Gate[SubscriptionGateView]
    Gate -->|notDetermined| Progress[ProgressView]
    Gate -->|trial / subscribed| Content[ContentView]
    Gate -->|expired| Paywall[PaywallView]

    Content -->|Not connected| Connection[ConnectionView]
    Content -->|Connected| Remote[ArcRemoteView]

    Connection --> Help[HelpSheet]
    Help --> Debug[ConnectionDebugView]

    Remote --> Status[StatusBarView]
    Remote --> Arc[TimerArc + TimerReadout]
    Remote --> Controls[ArcButton x7 + PointerButton + ScrollButton]
    Remote --> Keys[KeyPanel + KeyCaptureField]
    Remote --> Settings[RemoteSettingsView]
    Remote --> Tips[RemoteTipsOverlay]
```

### Arc layout

`ArcLayout` places everything on circles around a pivot just outside the bottom corner on the holding side, roughly where the base of the thumb rests.

| Ring | Radius (× unit) | Holds |
|------|-----------------|-------|
| Pocket | inner / φ ≈ 0.43 | Scroll (36°), in the notch under the main button; the optional Right click (66°) |
| Base | pocket / φ ≈ 0.27 | The optional Black screen (20°) |
| Inner | 0.70 | Previous (23°), the main button (49°), and Next or Pointer (75°) |
| Outer | 1.08 | Reset timer (29°), Start/Pause (41°), Keep screen on (53°), Settings (65°), Keyboard (77°); the optional Start slideshow (17°) and End slideshow (6°) |
| Timer | outer + (outer − inner) / φ ≈ 1.315 | Timer arc with one tick per 3 minutes, longer every 15 |
| Readout | one more golden step out | Time and caption |

`unit` is the screen width, capped at 55% of the height so the arcs fit short screens. Angles are measured at the pivot from the bottom edge. Switching `Handedness` mirrors the pivot to the other corner.

`ArcArrangement` holds what the user can change: the main button (`arcMainButton`), sizes (`arcButtonSizes`, 0.7 to 1.6 times the default), positions (`arcButtonPositions`) hidden buttons (`arcHiddenButtons`) and added optional buttons (`arcAddedButtons`). Android stores the same five under the same names.

- The main button is Pointer unless the user picks another. It takes Next's slot in the middle of the inner row, and Next takes the slot the main button left empty. In a layout with moved buttons, only the two that trade places move.
- A layout saved before there was a main button (positions but no `arcMainButton`) keeps Next as the main button and starts with the keep-screen-on button hidden, so nothing lands on a button the user placed.
- Next and Previous act on touch-down (`actsOnPress`), which saves the length of the tap. Like the held buttons, they can't start arrange mode.
- In arrange mode a tap selects a button to resize or make main. Any button except Settings can be hidden (the minus badge) and put back from the Hidden row. Reset clears all of it.
- Buttons in `ArcControl.optional` (Right click, Black screen, Start slideshow, End slideshow) start hidden, in new and saved layouts alike, until the user adds them from the Hidden row.

Custom button positions are stored normalized (distance from the pivot in units, x across and y up), so a saved layout mirrors with the holding hand and scales to other screen sizes.

The landing page (`index.html`) and App Store panels (`marketing/appstore/rings.js`) redraw the same rings from these constants. Change them in all three places together.

### Timer

`PresentationTimer` ticks once a second and owns the haptics: an interval pulse, three pulses at the halfway point, a long buzz at the limit, and two pulses every 30 seconds of overrun. `TimerTint` maps progress to the four colors (mint under 75%, amber from 75%, orange from 90%, coral when over).

`TimerArc` doubles as the limit picker. Dragging along it while stopped sets 0 to 90 minutes, with a light magnet on multiples of 5; hit testing is disabled while the timer runs.

Elapsed time is measured from dates, not counted ticks, so it stays right after the phone sleeps. Alerts look for marks passed since the last tick for the same reason. While `keepScreenOn` is set and the remote is showing, the app disables the idle timer (`FLAG_KEEP_SCREEN_ON` on Android).

Every state change is pushed to `LiveActivityManager`, which updates the `DeckLiveActivity` widget extension on the Lock Screen, in the Dynamic Island and in the watch's Smart Stack. The Live Activity starts when a receiver connects. Until the timer starts it shows the computer's name and a Start button instead of 00:00. In Always On (`isLuminanceReduced`) the buttons keep their place but lose their background, because the first tap only wakes the screen. If the link drops while time is on the clock it stays and says "Disconnected".

The system draws the clock and the bar from dates, so they move while the app sleeps. The activity's `staleDate` is the end of the limit, which makes the system redraw it for overtime.

Its buttons are `LiveActivityIntent`s (`LiveActivityIntents.swift`), which the system performs in the app's process. A slide button first checks the link, reconnects for up to 6 s if the phone has slept, and otherwise drops the command.

### Pointer

`PointerController` moves the Mac's cursor while the pointer button is held. `PointerMode` (a setting) picks what drives it. Both modes send the same `ptr:m:` moves, so the Mac doesn't know which is in use.

Aim (the default) turns the phone into an air mouse:

- A press shorter than 0.18 s is a click. Motion is ignored until the press is clearly a hold, so a click never nudges the cursor. Turning the phone 2° (`aimSlop`) makes it a hold before the 0.18 s are up, and then it no longer clicks.
- Device motion is sampled at 100 Hz. Horizontal motion is rotation about the world's vertical axis (rotation rate projected onto gravity), so it works whether the phone is held flat or upright. Vertical motion is rotation about the horizontal axis perpendicular to the phone's long edge.
- Rates are smoothed, passed through a small deadzone to hide tremor, and scaled by `1800 × sensitivity` points per radian.
- With Spotlight on, `spot:1` is re-sent twice a second as a heartbeat.

Either mode sends `ptr:snap:1` or `ptr:snap:0` when tracking begins, from the Snap to Buttons setting, preceded by `ptr:pull:<level>` from Snap Strength when snapping is on. The desktop receiver handles snapping and sends `ptr:snapped` for haptic feedback.

Trackpad follows the thumb instead:

- `PointerButton`'s drag gesture keeps reporting after the thumb leaves the button, and `dragChanged` turns each step of travel into a move. The app opts in to 120 Hz (`CADisableMinimumFrameDurationOnPhone`), because thumb positions arrive once per screen frame.
- The cursor waits for 3 points of travel, so a tap doesn't nudge it. A press that never travels and ends within 0.3 s is a click.
- Gain is `1.5 × sensitivity`, multiplied by up to 3.5 as thumb speed rises, so slow travel is precise and a quick swipe crosses the Mac's screen.
- A resting thumb sends nothing, so a 0.5 s timer starts tracking for a still hold and carries the Spotlight heartbeat.

### Scroll

`ScrollController` scrolls the Mac while the scroll button is held and the thumb slides away from it, in either pointer mode. Content follows the thumb. Travel off the main axis by less than half is dropped so a vertical scroll stays vertical, and gain rises with thumb speed like the trackpad's. On the Mac, `PointerService` posts pixel scroll-wheel events at the cursor and carries sub-point remainders.

Two taps on the button (each under 0.25 s, at most 0.4 s apart) set `isLocked`. `ScrollLockSurface` then covers the remote and feeds the same drag handling from anywhere on it. Two taps or a still press of 0.7 s (`unlockHold`) unlock it. Losing the connection or leaving the app also ends the lock.

### Keyboard

`KeyboardController` types on the Mac from the iPhone's own keyboard, so the keypad, dictation and every input language behave as they do elsewhere on the phone.

- `KeyCaptureField` is an invisible `UITextField` that becomes first responder. Autocorrection, auto-capitalization and smart punctuation are off: text is sent as typed.
- Each change is diffed against `draft`, the text the Mac has been sent since its caret last moved, and goes out as one `edit`: backspace the part that changed, type the new tail. That one path covers plain typing, Hangul composing in place and dictation revising its own words. Changes are held back while there is marked text, so Japanese and Chinese input send committed text only.
- Backspace with an empty draft still sends a backspace. Return, the panel's keys, a shortcut and a pointer click all clear the draft, because the Mac's caret may have moved.
- ⌃, ⌥, ⇧ and ⌘ are sticky for one key and can be armed together (`armed`). With the Korean keyboard up, 2-Set jamo are mapped back to the Latin letter on the same key, so ⌘ then ㅊ is ⌘C.
- The remote ignores the keyboard safe area, so the arcs stay where they are and are covered. `KeyPanel` is laid out separately and rides on top of the keyboard. Its top row is the draft, or the message box, with a second `PointerButton` on the holding-hand side. Under it is a bar of three glass capsules: ⌘ and the message box toggle; a strip of keys that scrolls sideways and fades at both ends (which keys and their order are `StripKey` values saved in `keyboardStripKeys`, edited in Settings → Keyboard Bar by `StripKeyEditor`); and the `ArrowPad` with the dismiss key, on the holding-hand side.
- `ArrowPad` is one drag gesture. Past 14 points from where the thumb landed, the larger axis of the travel picks the arrow; inside 8 points it stops. The key is sent at once, then repeats every 70 ms after a 400 ms pause, from a `Task` that is cancelled when the direction changes or the thumb lifts. It presses with `keepModifiers`, so armed modifiers last for the whole hold and are released when it ends.
- The message box (`isComposing`) is a second, visible `UITextField`, `ComposeField`, with autocorrection on. It takes first responder from the capture field directly, so the keyboard never drops, and `KeyCaptureField` neither takes it back nor treats losing it as the keyboard closing while `isComposing` is set. Send posts the whole text as one `edit` with nothing to delete. With the box empty, Return and backspace go to the Mac as keys. A character typed while a modifier is armed is caught in `shouldChangeCharactersIn` and sent as a shortcut instead.
- The keyboard closes when the app goes to the background, so the Mac gets its input source back.

### Subscription

```mermaid
stateDiagram-v2
    [*] --> notDetermined: Launch
    notDetermined --> subscribed: Active entitlement
    notDetermined --> trial: First launch, or within 7 days
    notDetermined --> expired: Trial over
    trial --> subscribed: Purchase
    trial --> expired: Day 8
    expired --> subscribed: Purchase or restore
    subscribed --> expired: Subscription ends
```

`SubscriptionManager` (StoreKit 2, `@Observable`) checks the product's subscription status, falls back to `Transaction.currentEntitlements`, then falls back to `TrialTracker`. The trial start date is stored in the Keychain so it survives reinstalling. `PaywallView` wraps Apple's `SubscriptionStoreView`.

### State management

| State | Type | Scope |
|-------|------|-------|
| Connection | `iPhoneConnectionManager` (`ObservableObject`) | App |
| Timer | `PresentationTimer` (`ObservableObject`) | App |
| Subscription | `SubscriptionManager` (`@Observable`) | Environment |
| Pointer | `PointerController` (`ObservableObject`) | `ArcRemoteView` |
| Keyboard | `KeyboardController` (`ObservableObject`) | `ArcRemoteView` |
| Preferences | `@AppStorage` | Per view |

## Mac app

### Structure

`DeckMacApp` declares a `MenuBarExtra` and a `Settings` scene. `LSUIElement: true` keeps it out of the Dock. `AppCoordinator` owns the services and view models:

| Type | Role |
|------|------|
| `MacConnectionManager` | Advertising, session, watchdog, Local Network probe, Bluetooth fallback |
| `BluetoothPeripheralTransport` | Bluetooth LE service the iPhone falls back to |
| `KeystrokeService` | Key down and key up `CGEvent`s for a `RemoteCommand`. For a `KeyboardMessage`: backspaces, Unicode text (`keyboardSetUnicodeString`, at most 20 UTF-16 units per event) and ⌘ shortcuts, posted in order on a serial queue |
| `KeyboardLayoutService` | Holds the Mac on its Latin input source while the iPhone types, so an input method doesn't recompose finished text, and restores it when the keyboard closes or the iPhone disconnects. Finds the key code for a ⌘ shortcut on the current layout |
| `PointerService` | Mouse-moved, click and scroll-wheel `CGEvent`s; carries sub-point remainders; keeps the cursor on a display |
| `SpotlightOverlay` | Click-through dimming windows on every display with a hole at the cursor |
| `PointerSnapService` | Caches the frames of the frontmost window's clickable elements from the Accessibility API and bends a cursor position toward the nearest |
| `PermissionService` | Accessibility status, prompt, polling. `fixPermission` clears a stale entry left by an older copy (`tccutil reset`) before asking again |
| `AppRelauncher` | Quits and reopens Deck |
| `UpdateChecker` | Asks the GitHub releases API for a newer tag at most once a day |
| `PreferencesManager` | Onboarding state, debug menu, launch at login (`SMAppService`) |
| `MenuBarViewModel`, `WelcomeViewModel` | UI state for the menu and the setup guide |

### Launch sequence

1. Check Accessibility and schedule the update check.
2. Start advertising immediately. Discovery is never gated on Accessibility or on finishing the setup guide; Accessibility only decides whether received commands become input events.
3. If Accessibility is off, poll for it once a second.
4. When it flips on, relaunch after 1.5 s. macOS only applies a new Accessibility grant to a fresh process.
5. Show the setup guide if onboarding is incomplete, skipping past the permission step after an automatic relaunch.

### Input injection

Key and mouse events are posted to `.cghidEventTap` from a `.hidSystemState` source, so they reach whichever app is frontmost. Both need Accessibility permission. The Spotlight overlay does not: "off" must always get through.

`SpotlightOverlay` builds one borderless window per screen at the shielding window level, so it sits above full-screen slideshows. The dim is 65% black with a hole 13% of the display height in radius, redrawn at 60 Hz. If no pointer traffic arrives for 2 seconds it hides itself, so a dropped connection cannot leave the screen dimmed.

### Snap to Buttons

With snapping on, `PointerService` adds the iPhone's deltas to a free position rather than to the cursor, and draws the cursor at `PointerSnapService.pull(freePosition)`. The pull is a pure function of the free position: full strength on an element, fading to nothing 28 points outside it. The free position keeps travelling while the cursor is held, so enough motion always carries it off, and nothing jumps. An element up to 28 points across holds the cursor at its centre; a bigger one only keeps it 14 points off its edges. The free position restarts from the cursor at each hold and after a second without moves. These distances are for Medium Snap Strength: Light scales the radius and the inset by 0.6, Strong by 1.6 (`PointerSnapService.setStrength`).

Targets come from the frontmost app's focused window and menu bar, read with `AXUIElementCopyMultipleAttributeValues` on a background queue: buttons, links, checkboxes, radio buttons, pop-up buttons, menu items and text fields that are enabled and on screen. While a menu-bar menu is open, its items are the only targets. A scan runs at most every 0.4 s while the cursor moves, straight after a click or scroll, and stops after 0.4 s or 4000 elements. Targets older than 2 s are ignored. `AXManualAccessibility` is set on each app once so Electron apps build their tree.

Not covered: content an app draws itself without accessibility (slides in a slideshow, canvases), the Dock, other apps' windows, and pop-up and context menus.

## Apple Watch app

### Relay

```
Watch → WCSession.sendMessage → iPhone → Bluetooth LE → Mac or Windows
                                     ↳ MCSession → Mac
```

`WatchConnectionManager` sends `["command": "next"]`. The iPhone relays it as a `RemoteCommand` and replies with `connectedToMac`. The iPhone also pushes `connectedToMac` through `updateApplicationContext` whenever its connection changes. A command that fails is retried up to 3 times at 0.5 s intervals.

The watch has no direct path to the Mac, and Local Network privacy does not apply to it.

### Input methods

| Method | Implementation |
|--------|----------------|
| Buttons | SwiftUI buttons in `WatchGlassButtonStyle`: Liquid Glass on watchOS 26, a drawn lookalike on earlier versions |
| Double tap | `.handGestureShortcut(.primaryAction)` on the Next button (watchOS 11+). In Wrist Flick mode the shortcut moves to the flick on/off toggle. |
| Wrist flick | `GestureManager` reads `rotationRate.x` at 50 Hz. Above 3.0 rad/s triggers, with a 0.8 s cooldown or a 3 s lock. |
| Digital Crown | `.digitalCrownRotation`; each whole detent sends one command |

`ExtendedSessionManager` holds a `WKExtendedRuntimeSession` (`self-care` background mode) so the app stays in front during a talk, and starts a new session when one expires.

iPhone and watch share one timer. Each sends its whole `TimerState` (`Shared/TimerState.swift`) under the key `timer` when something changes, by `sendMessage` if the other is reachable and by `updateApplicationContext` otherwise. The state with the latest `changedAt` wins. Both count from its dates, so no ticks are sent. `WatchTimer` plays the wrist alerts at halfway, at the limit and every 30 seconds over, if Haptic Alerts is on on the iPhone.

In Always On, `WatchGlanceView` replaces the buttons with the time, the progress bar and the end time.

## Apple app threading

MultipeerConnectivity and WatchConnectivity deliver delegate callbacks on background queues. The connection managers hop to the main queue before touching `@Published` state. `SubscriptionManager` is `@MainActor`. `GestureManager` processes motion on its own serial queue and publishes on the main queue.
