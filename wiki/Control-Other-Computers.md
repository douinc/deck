# Control Other Computers

Deck for Mac can send this Mac's keyboard and trackpad to another computer, over Bluetooth LE. The other computer needs a [[USB-Receiver]], or Deck running on it (Mac or Windows). The Mac acts as a remote and speaks the same [[Protocol]] as the phones, so receivers need no update.

## Use

1. In Deck's menu bar menu, turn on **Control Other Computers**. A dock appears on the edge of the screen. Drag it anywhere on any display: near an edge it attaches, elsewhere it floats.
2. Click **+** and choose a receiver.
3. Click the computer, or press ⌃⌥1 to ⌃⌥9 from any app. The screen's edge glows in its color while it has your keyboard.
4. **Tap Shift five times** in a row to return, with no more than half a second between taps. Another key or a click in between starts the count again. The computer's own shortcut also returns, and another computer's shortcut switches to it.

Right-click a computer to change its name, icon and color, or to remove it.

Control returns to the Mac by itself if the connection drops, the Mac sleeps or its screen locks.

## How it works

| File in `MacApp/RemoteControl/` | Contents |
|---|---|
| `RemoteControlService.swift` | Which computer has control, the Bluetooth link, saved computers |
| `RemoteInputCapture.swift` | The event tap that takes the input, the Shift taps, and keys to messages |
| `ShortcutKeys.swift` | ⌃⌥1 to ⌃⌥9 |
| `ComputerDockController.swift` | The windows: dock, status card, glow |
| `DockGeometry.swift` | Placement on an edge, and the dock's shape |

- `Shared/BluetoothCentralTransport.swift` is the same link the iPhone uses. The last computer stays connected for 5 minutes, so returning to it is instant. Switching to a different one reconnects.
- The dock takes the keyboard focus during control. Keys that skip the event tap (another app has secure input on) arrive there and are still sent.
- Screen sharing and KVM apps that control this Mac post mouse positions without distances. Movement is then the change in position, and pushing against a screen edge keeps the other cursor moving slowly.
- What a connected phone does on this Mac isn't passed on.

## Limits

- Dragging needs Deck 2.6.0 on the other computer, or a USB receiver with firmware 1.1.0 ([update it](USB-Receiver#update)). Older ones get whole clicks. Only the left button drags.
- The protocol has whole key presses only: no holding a key down in games, no F1 to F12.
- Keys are sent as the characters of the Mac's Latin layout. Through a USB receiver, the other computer's own input source composes Korean and Japanese; ⌃Space switches it on a Mac, but there is no 한/영 key for Windows yet. A Mac or Windows PC running Deck gets Latin letters only.
- A USB receiver plugged into this same Mac blocks control of all USB receivers, because its key presses would be captured and sent again without end.
- The link is not encrypted, like every Deck connection. Don't type passwords through it.
