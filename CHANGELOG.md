# Changelog

## v2.6.0

- Drag with the mouse while your Mac controls another computer: move windows and files, select text, or press and hold. Deck on the other computer needs this version, and a Deck USB receiver needs firmware 1.1.0. Without it, clicks work as before.
- Update Deck USB receivers from Deck for Mac or Windows. Plug one in to see its firmware version and update it in about ten seconds: on Mac in Settings → **USB Receivers**, on Windows in the tray menu.
- Two quick clicks sent to a Mac now count as a double click.

## v2.5.1

- Deck for Mac and Windows now updates itself. It checks once a day and prepares the new version in the background. Deck never restarts on its own: the new version opens the next time you start Deck, or right away with **Restart to Update** in its menu.
- On Mac, you can also choose **Check for Updates…** in the menu bar menu.
- Install this version yourself once; the ones after it arrive on their own. Deck from the Microsoft Store is updated by the Store.

## v2.5.0

- Control another computer with your Mac's keyboard and trackpad, through a Deck USB receiver or Deck on that computer. Turn on **Control Other Computers** in the Mac's menu bar for a dock on the edge of the screen: click a computer or press ⌃⌥1 to ⌃⌥9, and tap Shift five times to return. Drag the dock anywhere on the screen or attach it to an edge, and choose each computer's name, icon and color.

## v2.4.2

- The Apple Watch app has new glass buttons. On watchOS 26 they are Liquid Glass. Only the Next button is colored, also in Wrist Flick mode.
- Choose the color of the Next button on Apple Watch in Settings → Button Color.
- The iPhone's Lock Screen and Dynamic Island show the time left, when the talk ends and a progress bar that moves, with overtime in red. Change slides and start or pause the timer right there. Before the timer starts they show the computer's name and a Start button.
- The timer is now shared between iPhone and Apple Watch: start, pause or reset it on either one. The watch shows the limit as a ring around Next and taps your wrist at halfway, when time is up and every 30 seconds after that.
- With your wrist down, the watch shows the time left in large digits, a progress bar and the end time.
- On an always-on display, the Lock Screen's buttons fade to faint symbols, because the first tap only wakes the screen.
- If the connection drops, the Lock Screen says so and the timer stays.
- Fixed the Lock Screen's progress bar and colors standing still while the timer ran, and a time limit set before connecting not showing there.
- Add more buttons to the iPhone and Android remote: right click, black screen, start slideshow and end slideshow. Open Arrange Buttons and tap one in the **Hidden** row. Right click needs this version on the Mac, Windows PC or USB receiver too.
- Name your Deck USB receivers on iPhone and Android, and pick an emoji or photo as the icon, so several are easy to tell apart: Settings → **USB Receivers**. Without an icon of its own, a receiver now shows the Deck logo, which its case is shaped after. Works with receivers you already have.
- In Settings on iPhone and Android, set the timer's interval and duration with sliders instead of long lists. The duration can be any five-minute step up to 90 minutes.
- Before the timer starts with no limit set, the iPhone and Android remote shows the time of day instead of 00:00.
- `just flash-usb` waits for the board to restart, and reports a failed update as an error.
- The Deck USB case has a second triangular opening, in the middle card, and no longer has a hole over the reset button.

## v2.4.0

- On iPhone and Android, choose the main button, the largest one under your thumb. It is now the pointer; Next and Previous sit on either side of it. If you had already arranged your buttons, Next stays the main button until you change it in Settings.
- Change the size of each button in Arrange Buttons. Tap a button to select it, then use the slider or **Make Main**.
- Double-tap the scroll button to lock scrolling. The whole screen then scrolls the computer until you double-tap again or hold still.
- A new button on the outer arc keeps the phone's screen on, or lets it turn off. The same switch is in Settings.
- The timer limit goes up to 90 minutes, on the arc and in the presets.
- The timer keeps correct time after the phone has slept.
- Deck is available in Korean, Japanese, Simplified Chinese, Spanish, French, German and Brazilian Portuguese on iPhone, Apple Watch, Android, Mac and Windows, and on the website. It follows the device's language.
- Modifier keys, arrow keys and the rest of the keyboard bar tap back more firmly. Shortcuts, the timer buttons, Settings and opening or closing the keyboard now tap back too.
- On the Mac, shortcuts sent from the phone's keyboard now work for the app switcher (⌘⇥), Mission Control (⌃ with arrows) and characters typed with Shift, such as ⌘?.
- The connection screen shows a different icon for Mac, Windows and Deck USB receivers.
- Next and Previous change the slide as soon as you touch them, not when you lift your finger. To arrange buttons, touch and hold one of the others.
- In Aim mode the cursor starts moving as soon as you turn the phone, and follows it more closely.
- In Trackpad mode the cursor starts after a shorter slide of the thumb.
- Deck USB keeps a faster, steadier Bluetooth connection to the phone.
- Deck USB has an open-source 3D-printable case. Files and instructions are in the [wiki](https://github.com/douinc/deck/wiki/USB-Receiver#case).
- The glowing edge shown while scrolling is locked follows the shape of the phone's screen.

## v2.3.3

- On iPhone and Android, choose Snap Strength (Light, Medium or Strong) under Settings → Pointer. A stronger snap reaches buttons from farther away and holds the cursor longer. Mac and Windows receivers need this release; older receivers keep Medium.
- The snap haptic is firmer at every level. The old Medium tick is now Light, Medium is a crisp tap and Strong is a heavy tap.

## v2.3.2

- On iPhone and Android, choose separate haptic strengths for controls and snapping under Settings → Haptics. Both default to Medium. Timer alerts keep their existing settings.
- Windows now supports Snap to Buttons. The cursor glides toward accessible controls, a ring tightens around it, and the connected phone gives a light tap.
- Android continues looking for the receiver when Bluetooth packet-size negotiation stalls.
- Updated the iPhone pointer instructions to cover both Mac and Windows.

## v2.3.1

- The Mac pointer eases toward nearby controls. A ring around the cursor tightens as the pull grows stronger and fades when you pause.
- iPhone and Android give a light tap when the Mac pointer snaps to a control. Update both devices to 2.3.1 for haptic feedback.
- Added an Android remote and a Windows x64 receiver. Both phones can control either desktop over Bluetooth LE.

## v2.3.0

- Added a customizable keyboard bar, combined modifiers and navigation keys.
- Added Snap to Buttons on Mac to help the pointer reach nearby controls.

## v2.2.0

- Added remote typing, Trackpad mode, scrolling and the option to hide remote buttons.

## v2.1.0

- Added Bluetooth LE fallback when iPhone and Mac cannot connect over Wi-Fi.

## v2.0.0

- Added the thumb layout, motion pointer, Spotlight and adjustable timer arc.

## v1.7 (historical)

Wrist Flick is available again in the current Apple Watch app. See the [user guide](https://github.com/douinc/deck/wiki/User-Guide) for gesture settings.

- Removed CoreMotion wrist flick gesture detection from Apple Watch app due to unreliable production behavior
- Added double-tap gesture support (`handGestureShortcut(.primaryAction)`) for advancing slides on watchOS 11+ (Apple Watch Series 9+ / Ultra 2)
- Note: Double-tap requires the watch display to be active (wrist raised); it does not work in always-on / luminance-reduced state
