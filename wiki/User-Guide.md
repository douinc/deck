# User Guide

How to set Deck up and what every control does. For problems, see [[Troubleshooting]].

## Set up

[App Store](https://apps.apple.com/en/app/deck-presentation-remote/id6758130180) · [Google Play](https://play.google.com/store/apps/details?id=com.dou.deck&pcampaignid=web_share) · [Mac and Windows downloads](https://github.com/douinc/deck/releases/latest)

1. Open the Windows executable or drag Deck from the Mac DMG into Applications and open it. On Mac, enable Deck under **System Settings → Privacy & Security → Accessibility**.
2. Turn on Bluetooth, open Deck on your phone and grant Bluetooth access. Android calls this **Nearby devices** on Android 12+ and **Location** on earlier versions. For iPhone and Mac on the same Wi-Fi, allow **Local Network** access.
3. Tap your computer’s name. Bring the slideshow or document to the front on the computer. Deck sends input to the active app.

| Phone | Mac (macOS 14+) | Windows (x64) |
|---|---|---|
| iPhone (iOS 18+) | Local Wi-Fi with Bluetooth LE fallback | Bluetooth LE |
| Android (8.0+) | Bluetooth LE | Bluetooth LE |

For Bluetooth connections, turn on Bluetooth on both devices. The Windows adapter must support the Bluetooth LE peripheral role so Deck can advertise the PC to nearby phones. Apple Watch (watchOS 10+) connects through a paired iPhone. Wear OS support is planned.

## Phone remote

The remote is laid out on arcs around the thumb of the hand holding the phone.

![The Deck remote](https://raw.githubusercontent.com/douinc/deck/main/public/web/remote.webp)

| Control | Where | What it does |
|---------|-------|--------------|
| **Pointer** | Inner arc, large white button | Hold and aim to move the cursor. Tap to click. |
| **Next** | Inner arc, above the pointer | Next slide (right arrow key) |
| **Previous** | Inner arc | Previous slide (left arrow key) |
| **Scroll** | Under the pointer | Hold and slide your thumb to scroll what is under the cursor. Double-tap to lock scrolling. |
| **Reset timer** | Outer arc | Sets the timer back to zero |
| **Start / Pause timer** | Outer arc | Green play when stopped, orange pause when running |
| **Keep screen on** | Outer arc, sun icon | Keeps the phone's screen on while the remote is open, or lets it turn off as usual |
| **Settings** | Outer arc | Opens the settings sheet |
| **Keyboard** | Outer arc, above the pointer | Opens your phone keyboard to type on the computer |
| **Timer arc** | Outside the buttons | Shows remaining time. Slide along it to set a limit. |
| **Disconnect** | Top right | Disconnects from the computer after a confirmation |

Any button can be the large one: see [Arranging buttons](#arranging-buttons).

The first time you connect, a tips card explains these controls.

### Timer

- **Set a limit:** with the timer stopped, slide your thumb along the timer arc. It moves in 1-minute steps up to 90 minutes and catches lightly on every fifth one. Slide to zero for no limit. Settings has a slider for it too.
- **With a limit** the readout counts down, then counts up the overrun with a `+`.
- **With no limit** the readout shows the time of day until you start, then elapsed time, and the arc sweeps once a minute.
- The arc cannot be changed while the timer is running, so a stray thumb can't alter it mid-talk.
- **Keep the screen on:** the sun button on the outer arc keeps the phone from locking for as long as the remote is open. It is on by default. If you turn it off and the phone locks, buzzes may come late and the computer may disconnect.

Colors follow how much of the limit is used:

| Used | Color |
|------|-------|
| Under 75% | Mint |
| 75% and over | Amber |
| 90% and over | Orange |
| Over time | Coral |

Haptic alerts, when **Haptic Alerts** is on in Settings:

| When | Feel |
|------|------|
| Every interval (30 sec, 1, 2, 5 or 10 min; default 1 min) | One pulse |
| Halfway through the limit | Three pulses |
| Time's up | One long buzz |
| Every 30 seconds over time | Two sharp pulses |

On iPhone the timer appears as a Live Activity on the Lock Screen and on supported devices in the Dynamic Island. It shows the time left, when you will finish and a progress bar. Its buttons change slides and start or pause the timer. If iOS asks, unlock the phone first. Before you start the timer, it shows the connected computer and a **Start timer** button. On an always-on display, iOS hides the seconds; the end time stays. The buttons fade there: tap once to wake the screen, then use them. On Android, allow notifications to see the timer in the background.

### Pointer

The pointer has two modes, chosen under Settings → Pointer.

- **Aim** (the default): **hold** the pointer button and aim the phone like a laser pointer. Turning right moves the cursor right; tilting up moves it up.
- **Trackpad**: **hold** the pointer button and slide your thumb across the screen. The cursor follows your thumb; a quick swipe carries it further than a slow one. The phone can stay still, which suits a lectern or a table.
- **Tap** the pointer button to left-click where the cursor is.
- **Right click**: add the right-click button in [Arrange Buttons](#arranging-buttons), then tap it to right-click where the cursor is. The computer or USB receiver needs Deck 2.4.2 or later; an older one ignores it.
- **Spotlight** (Settings → Pointer) dims the screen around the cursor while you hold the button. It covers every display and lifts when you let go.
- **Snap to Buttons** (Settings → Pointer) gently pulls the cursor toward nearby buttons and links in the active window. Keep moving to pull away. Snapping is on by default and requires Deck 2.3 or later on Mac or 2.3.2 or later on Windows. With Mac 2.3.1 or Windows 2.3.2 and later, a ring tightens around the cursor as it approaches a control. iPhone and Android remotes running 2.3.1 or later give a light tap when the cursor snaps into place. With phone app version 2.3.2 or later, adjust that tap or turn it off under Settings → Haptics. If the tap is hard to feel, choose Strong. Choose **Snap Strength** (Light, Medium or Strong) under Snap to Buttons: a stronger snap reaches buttons from farther away and holds the cursor longer. Receivers older than the setting always use Medium.
- **Pointer Speed** (Settings → Pointer) makes the cursor travel less or more for the same movement.

The pointer needs Deck 2.0 or later on the Mac.

### Scroll

Put the cursor over what you want to scroll. Then hold the scroll button and slide your thumb: the content follows it, up, down or sideways. A quick slide scrolls further than a slow one. Scrolling needs Deck 2.2 or later on the Mac.

**Scroll lock.** Double-tap the scroll button to scroll with the whole screen: the edges glow, the phone taps back, and a slide anywhere scrolls the computer. Double-tap again, or hold still until the ring fills, to get the buttons back.

### Keyboard

Point at a text field, tap the pointer button to click it, then tap the keyboard button and type.

- Use your phone’s keyboard to type or switch languages. For native dictation, tap the microphone at the bottom right on iPhone or use voice input on your Android keyboard, such as Samsung Keyboard on Galaxy. The resulting text goes to the focused field.
- A line on top of the keyboard shows what you've typed. Under it is a bar of keys your phone’s keyboard doesn't have.
- **Key strip.** The middle of the bar has **esc**, **tab**, **⌃**, **⌥**, **⇧**, forward delete, **home**, **end**, **pgup** and **pgdn**. Slide it sideways to reach the ones that don't fit. To choose which keys appear and in what order, go to **Settings → Keyboard Bar**: drag to reorder, swipe or tap ⊖ to remove, tap ⊕ to add one back.
- **Arrow pad.** Hold the round pad and slide your thumb towards an arrow. That arrow key goes to the computer and repeats until you lift or come back to the middle. Slide round to another side to change direction.
- **Shortcuts.** Tap **Ctrl** then **A** on Windows or **⌘** then **A** on Mac to select all. Combine modifiers for shortcuts such as **⌘ ⇧ Z** on Mac. On Windows, Command maps to Ctrl and Option maps to Alt. Hold an arrow after tapping Shift to select text.
- **Message box.** Tap the pencil key to write on the phone first. Here you can move the caret, paste and use autocorrection, because nothing reaches the computer until you tap send or Return. With the box empty, Return and backspace go straight to the computer. Tap the pencil again, or pull the box down by its handle, to go back to typing as you go.
- The pointer button sits beside the line of text, so you can aim and click somewhere else without putting the keyboard away.
- Tap the keyboard-down key, or anywhere above the panel, to go back to the remote.

While the keyboard is open, the Mac switches to its Latin input source (ABC, U.S. and so on) and switches back when you close it. Pick the language on the phone’s keyboard instead.

Typed text is not guaranteed to be encrypted on its way to the computer. Don't type passwords or other secrets on a network you don't trust.

The keyboard needs Deck 2.2 or later on the Mac. ⌃, ⌥, ⇧, forward delete, home, end, pgup and pgdn need Deck 2.3 or later on the Mac; an older one ignores them.

### Arranging buttons

1. With the timer stopped, touch and hold any button except Next, Previous, the pointer and scroll for about a second. The buttons start to wobble.
2. Drag each button to where your thumb wants it. Tap one to select it, then use the slider at the top to resize it, or **Make Main** to make it the large button.
3. Tap the **−** on a button you don't use to hide it. Hidden buttons wait in the **Hidden** row at the top; tap one to bring it back. Settings can't be hidden. **Right click**, **Black screen**, **Start slideshow** and **End slideshow** start out there: tap one to add it to the remote.
4. Tap **Done** or any empty space. **Reset** restores the default arcs, sizes and main button, and shows the standard buttons again.

Your layout is saved and mirrors itself when you switch holding hand. Arranging is locked while the timer runs.

### USB receivers

With more than one [[USB-Receiver]], give each a name and an icon. Open **USB Receivers** in Settings, or on the connection screen once you have connected to a receiver or one is in range. Receivers you have used stay in the list while they are unplugged.

- Tap a receiver to change its name. Clear the name to go back to `Deck USB XXXX`.
- Under **Icon**, pick an emoji, tap **+** for any other, or choose a photo. The Deck logo brings the usual icon back.
- To find out which one is which, connect to it: its light turns green.
- To remove one, tap it and choose **Forget**. On iPhone you can also swipe left. It comes back when you connect to it again.

Names and icons are saved on this phone only. Other phones show the receiver's own name and the Deck logo.

### Settings

| Setting | What it does |
|---------|--------------|
| **Holding Hand** | Left or Right. Flips the whole layout. |
| **Main Button** | Which button is the large one under your thumb. It trades places with the previous main button. |
| **Customize Buttons** | Opens Arrange Buttons, to move, resize and hide buttons |
| **Next Button Left-Clicks** | Next sends a left click at the cursor instead of the right arrow key. For slides and apps that advance on click. |
| **Pointer Mode** | Aim moves the cursor by pointing the phone; Trackpad moves it by sliding your thumb |
| **Spotlight** | Dim the screen around the cursor while the pointer button is held |
| **Snap to Buttons** | Pull the cursor onto nearby buttons and links on supported receivers |
| **Snap Strength** | Light, Medium or Strong: how far away buttons start to pull the cursor and how firmly they hold it |
| **Pointer Speed** | Cursor travel per movement |
| **Haptics → Controls** | Off, Light, Medium or Strong: how hard buttons, modifier and arrow keys, shortcuts and the pointer tap back. Letters you type follow the phone's own keyboard setting. Timer buzzes are not affected. |
| **Haptics → Snap to Buttons** | Off, Light, Medium or Strong: the tap when the cursor snaps onto a button. On Android, how different the levels feel depends on the phone. |
| **Keep Screen On** | Stops the phone from locking while the remote is open. Same as the sun button. |
| **Haptic Alerts** | Turn timer buzzes on or off |
| **Interval** | Slider: how often the regular pulse fires |
| **Duration** | Slider: time limit in five-minute steps, or no limit at the far left. Drag the timer arc to pick any minute. |
| **Test Haptic** | Plays the interval pulse |

### Connecting and help

Check the computer’s menu bar or tray if it does not appear. Keep the phone app open during your talk. On iPhone, **Help → Connection Diagnostics** provides details you can send to support. See [[Troubleshooting]] for platform-specific steps.

### Language

Deck follows your device's language: English, Korean, Japanese, Simplified Chinese, Spanish, French, German or Brazilian Portuguese. To use another one for Deck alone, go to Settings → Apps → Deck → Language on iPhone, Settings → Apps → Deck → Language on Android 13 or later, or System Settings → General → Language & Region → Applications on a Mac.

## Apple Watch

The watch sends commands through your iPhone, so the iPhone must be connected to the computer first. Until it is, the watch shows three steps for connecting.

![Deck on Apple Watch](https://raw.githubusercontent.com/douinc/deck/main/public/web/watch-product.webp)

| Way to change slides | How |
|----------------------|-----|
| **Tap** | The large button is Next. The small arrow is Previous. |
| **Double tap** | Tap index finger and thumb together twice for Next. Needs Apple Watch Series 9 or later, or Ultra 2, on watchOS 11, with the display awake. |
| **Wrist flick** | Flick forward for Next, backward for Previous. Turn on in Settings → Gesture Mode. |
| **Digital Crown** | Turn the Crown one notch to move one slide |

**Timer:** tap the time to start or pause, press and hold to reset. It is the same timer as on the iPhone, with the same limit: a ring around Next shows the time used. With your wrist down, the watch shows the time in large digits and when you will finish. It taps your wrist at halfway, when time is up and every 30 seconds after that, if **Haptic Alerts** is on in the iPhone app.

### Wrist Flick mode

The layout changes to Previous on top, Next at the bottom, and a hand icon in between. Tap the hand icon (or double tap your fingers) to turn flick detection on and off.

| Setting | What it does |
|---------|--------------|
| **Gesture Lock** | Wait 3 seconds between flicks so you don't skip slides by accident |
| **No Going Back** | Only move forward. Backward flicks are ignored and the Previous button is dimmed. |
| **Invert Gestures** | Swap which direction is Next |
| **Auto-toggle with Wrist** | Flicks turn on when you raise your wrist and off when you lower it |

Other watch settings: **Button Color** sets the color of the Next button, **Invert Crown** swaps the Crown direction, and **Show Tips** replays the first-run cards.

## Mac app

Deck lives in the menu bar. The icon is dimmed until a phone connects.

| Menu item | What it does |
|-----------|--------------|
| Status lines | Waiting for a phone, "Connected to …" with the last command received, or "Deck is paused" |
| **Fix: Allow Deck in System Settings…** | Shown when Accessibility is off. Opens the permission prompt. |
| **Fix: Allow Deck on the Local Network…** | Shown when macOS is blocking Local Network access (macOS 15 or later). Opens the pane. |
| **Pause Deck / Resume Deck** | Stop or start accepting connections |
| **Control Other Computers** | Shows a dock for using this Mac's keyboard, mouse and trackpad on another computer. See [[Control-Other-Computers]]. |
| **Update Deck USB Receiver…** | Shown when a [[USB-Receiver]] in one of this Mac's ports has older firmware. Opens Settings, where you update it. |
| **Setup Guide…** | Reopens the four-step guide |
| **Restart to Update** | A new version is ready. Deck checks once a day and prepares it in the background, and never restarts on its own. Without this, the new version opens the next time you start Deck. |
| **Check for Updates…** | Look for a new version now (Mac). |
| **Update Available** | Deck couldn't install the new version itself, for example because its folder can't be written to. |
| **Settings…** | Launch at Login, firmware of plugged-in USB receivers, permission status, Show Debug Menu, Reset Onboarding |
| **Quit Deck** | Quits |

With **Show Debug Menu** on, a Debug submenu adds Test Previous, Test Next, Show Debug Info, Copy Debug Info and Restart App.

## Windows app

Open the tray menu to see the connection status, choose **Start Listening** or **Stop Listening**, or turn on **Launch at Login**. **Restart to Update** appears when a new version is ready; without it, the new version opens the next time you start Deck. A [[USB-Receiver]] in one of the PC's ports is listed with its firmware version, and **Update** when there is a newer one. Windows accepts typing, shortcuts, pointer movement, clicks and scrolling. Spotlight works on both desktops. Snap to Buttons uses Windows UI Automation to find controls in the active window.

## Subscription

Both phone apps include a 7-day trial. Check the paywall for your local price. Manage your subscription in the store where you purchased it. On iPhone, open Settings → your name → Subscriptions. On Android, open Google Play → profile → Payments & subscriptions → Subscriptions. Both desktop receivers are free.
