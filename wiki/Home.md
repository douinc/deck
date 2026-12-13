# Deck

Use your phone to run a slideshow, point, scroll or type on a computer across the room.

[App Store](https://apps.apple.com/en/app/deck-presentation-remote/id6758130180) · [Google Play](https://play.google.com/store/apps/details?id=com.dou.deck&pcampaignid=web_share) · [Mac and Windows downloads](https://github.com/douinc/deck/releases/latest)

| Phone | Mac (macOS 14+) | Windows (x64) |
|---|---|---|
| iPhone (iOS 18+) | Local Wi-Fi with Bluetooth LE fallback | Bluetooth LE |
| Android (8.0+) | Bluetooth LE | Bluetooth LE |

For Bluetooth connections, turn on Bluetooth on both devices. The Windows adapter must support the Bluetooth LE peripheral role so Deck can advertise the PC to nearby phones. Apple Watch (watchOS 10+) connects through a paired iPhone. Wear OS support is planned.

## Using Deck

1. Open the receiver in the Mac menu bar or Windows tray. On Mac, grant Accessibility access.
2. Open Deck on your phone and tap the computer’s name.
3. Click the target window on the computer. Try Next in a slideshow or Keyboard in a text field.

The [[User-Guide]] covers Aim, Trackpad, scrolling, keyboard shortcuts, native dictation, the timer and Apple Watch gestures. For connection or permission problems, see [[Troubleshooting]].

[Watch the demo](https://youtu.be/OWpumppCfY8) · [Support](https://deck.dou.so/support)

## Development

- [[Getting-Started]] and [[Building]] cover local builds and distribution.
- [[Architecture]], [[Protocol]] and [[API-Reference]] explain the apps and how they communicate.
- [[Contributing]] and [[Feature-Ideas]] cover changes and future work.
