# Wire Protocol

Every Deck remote (iPhone, Android) talks to every Deck receiver (Mac, Windows) with the same UTF-8 strings. This page is the contract: a new remote or receiver that follows it works with every existing app. The Swift source of truth is `Shared/RemoteCommand.swift` and `Shared/BluetoothConfig.swift`.

| Role | Apps |
|---|---|
| Remote (sends) | iPhone (`iPhoneApp/`), Android (`AndroidApp/`), Mac controlling another computer (`MacApp/RemoteControl/`) |
| Receiver (acts) | Mac (`MacApp/`), Windows (`WindowsApp/`), [[USB-Receiver]] (`UsbReceiver/`) |

## Transports

| Transport | Remotes | Receivers |
|---|---|---|
| MultipeerConnectivity (Wi-Fi, Apple only) | iPhone | Mac |
| Bluetooth LE GATT | iPhone, Android, Mac | Mac, Windows, USB receiver |

Each message is one string. Over MultipeerConnectivity it is one `MCSession` data packet; over Bluetooth it is one GATT write or notification. Nothing is framed, length-prefixed or reassembled.

## Bluetooth LE

The receiver is the **peripheral** (GATT server, advertiser). The remote is the **central**.

| UUID | Name | Properties | Direction |
|---|---|---|---|
| `5B855ADD-EC3F-4473-B0C1-1F0FB7C6777A` | Deck service | primary service, advertised | |
| `232B5B42-120F-4649-AF36-3137E01105B2` | command | write, write without response | remote → receiver |
| `5AF8FB1C-DD88-4886-8C51-5A2805DCB3F3` | ack | notify | receiver → remote |
| `FB618688-1A02-413C-84E1-696CAA06FC69` | name | read | receiver → remote |

No pairing, bonding or encryption is required on any characteristic.

**Advertisement.** The service UUID, plus local name `Deck` where the platform allows it (Windows' `GattServiceProvider` can't set a local name). Remotes match on the service UUID only, never on the name. A 128-bit UUID leaves room for only a few characters of name anyway, so the real name lives in the `name` characteristic.

**Discovery (remote).**
1. Scan for the service UUID, keeping duplicates: a receiver that stops appearing for 10 s is gone.
2. For each new receiver, connect briefly, read `name` (the receiver's full display name, e.g. "Donny's MacBook Pro"), then disconnect. List it by that name. Back off 5 s before retrying a receiver that failed.

**Telling receivers apart.** Remotes show a different icon for each kind of receiver. It is only a hint: a `name` starting with `Deck USB ` is the [[USB-Receiver]], otherwise a receiver that advertises a local name is a Mac and one that doesn't is Windows. A receiver found over MultipeerConnectivity is always a Mac.

**Connecting (remote).**
1. Connect. Where the remote negotiates the MTU itself (Android: `requestMtu(517)`, plus high connection priority), do it now, before anything else, so `hello` isn't cut to 20 bytes. If Android receives no MTU callback within 1.5 seconds, it proceeds with service discovery using the default packet limit until a successful callback arrives. iOS negotiates on its own.
2. Discover the service and the `command`, `ack` and `name` characteristics.
3. Subscribe to `ack` notifications (write the CCCD). The link is ready when the subscription succeeds. Give up after 10 s from step 1.
4. Write `hello:<remote's device name>` to `command`, truncated to fit one packet. A peripheral can't otherwise learn the central's name.

**Writes.**
- Commands, clicks, keyboard messages, `hello:` and keepalives: **write with response**. A successful response proves the receiver got it.
- Pointer moves and scrolls (`ptr:m:`, `ptr:sc:`): **write without response**, at most one in flight. Sum deltas that arrive while the link is busy and send the sum when it frees up, so the cursor keeps up without a backlog.
- Every write must fit one packet: `MTU - 3` bytes. Long keyboard edits are split by the sender (see `kbd:e:` below).
- Before any write with response, send the pending summed motion first, so a click lands where the cursor ended up.

**Keepalive.** The remote writes `keepalive` every 3 s. The receiver answers with a notification `keepalive_ack` on `ack`. If neither a write response nor an ack has arrived for 15 s, the remote treats the link as dead and reconnects. The receiver drops a remote it hasn't heard from in 15 s.

**Stopping.** A receiver that stops listening removes the service. The remote sees the service invalidated (or the link drop) and reports the disconnect.

## Messages

All messages are UTF-8. Numbers use `.` as the decimal separator regardless of locale (format with `Locale.ROOT` / invariant culture).

### Slide commands

| String | Meaning | Mac key | Windows key |
|---|---|---|---|
| `next` | Next slide | → (124) | `VK_RIGHT` |
| `previous` | Previous slide | ← (123) | `VK_LEFT` |
| `start` | Start slideshow | Return (36) | `VK_RETURN`* |
| `end` | End slideshow | Escape (53) | `VK_ESCAPE` |
| `black` | Black screen | B (11) | `B` |
| `keepalive` | Link probe, no key | | |
| `keepalive_ack` | Receiver → remote reply, no key | | |

\* PowerPoint on Windows starts a slideshow with F5, and Return does nothing outside one. The Windows receiver sends `VK_F5` for `start`. Keynote and Google Slides on the Mac use Return.

An unknown string is ignored. That is how old receivers stay compatible with new remotes.

### Hello

`hello:<name>` — first write over Bluetooth after connecting. The receiver shows `<name>` as the connected device; until it arrives, a generic name ("iPhone" on the Mac, "Phone" on Windows). A remote that writes without subscribing to `ack` is still served, but gets no acks.

### Pointer (`ptr:`)

| String | Meaning |
|---|---|
| `ptr:m:<dx>,<dy>` | Move the cursor by (dx, dy) points, y down. One decimal place, e.g. `ptr:m:3.5,-1.0`. If one decimal doesn't fit the packet, send whole numbers. |
| `ptr:click` | Left click at the cursor |
| `ptr:rclick` | Right (secondary) click at the cursor. Receivers up to 2.4.0 ignore it. |
| `ptr:down` | Left button down, for a drag: `ptr:m:` moves drag until `ptr:up`. Receivers up to 2.5.0 ignore this and the next two. |
| `ptr:hold` | The button is still down. The remote sends it every 0.5 s during a drag; the receiver lets go on its own after 2 s without it. Ignored when the button is up. |
| `ptr:up` | Left button up. Harmless when it is already up. The receiver answers the sender with `ptr:candrag`. |
| `ptr:candrag` | Receiver → originating remote only, on the same path as `ptr:snapped`. A remote sends `ptr:up` after connecting and uses drags only if this comes back; otherwise it sends `ptr:click`. |
| `ptr:sc:<dx>,<dy>` | Scroll so the content under the cursor moves by (dx, dy) points, y down (natural scrolling: positive dy moves content down) |
| `ptr:spot:1` / `ptr:spot:0` | Spotlight on/off (Mac and Windows): dim every display except a circle around the cursor. While held the remote re-sends `ptr:spot:1` every 0.5 s; the receiver lifts the spotlight on its own after 2 s without any pointer traffic. |
| `ptr:snap:1` / `ptr:snap:0` | Snap to buttons (Mac and Windows). Windows support starts in 2.3.2. Sent as each hold begins. Receivers that can't find clickable elements ignore it. |
| `ptr:pull:light` / `ptr:pull:medium` / `ptr:pull:strong` | Snap strength, sent just before `ptr:snap:1`. Scales the pull radius (28 points at Medium) and the hold area by 0.6, 1 or 1.6. Receivers start at Medium and keep the last value; older receivers ignore it. Any other level is invalid. |
| `ptr:snapped` | Receiver → originating remote only, over MCSession (Mac) or a Bluetooth `ack` notification. One selection haptic when a target engages during a snap-enabled hold. Optional, ignored by older remotes. |

Numbers match `-?\d+(\.\d+)?`. Points are logical points: the Mac uses them as is, Windows scales them by the display's DPI. Receivers keep sub-point remainders between moves, so slow motion doesn't round to zero, and clamp the cursor to the displays.

Scrolling on Windows converts 1 point to 2 wheel units (about 60 points of finger travel per 120-unit notch); positive `dy` is a positive `WHEEL` delta, positive `dx` a negative `HWHEEL` delta.

### Keyboard (`kbd:`)

| String | Meaning |
|---|---|
| `kbd:s:1` / `kbd:s:0` | The remote's keyboard opened / closed. A receiver may lock its input method to Latin while open. |
| `kbd:e:<n>:<text>` | Press Backspace `n` times (the receiver caps `n` at 500; senders don't), then type `<text>` as Unicode, independent of the receiver's keyboard layout. Split on the **first** colon after `n` only: text may contain colons. A newline in the text is a Return key; a tab is a Tab key. |
| `kbd:k:<mods><key>` | One key press with modifiers. |
| `kbd:c:<mods><char>` | A shortcut: modifiers + one character. A bare character with no modifiers means ⌘ (the 2.2.0 form). |

`<mods>` is zero or more of `ctrl+`, `opt+`, `shift+`, `cmd+`, in any order when read, written in that order. At least one character is always left after them.

`<key>` names:

| Name | Mac | Windows |
|---|---|---|
| `return` | 36 | `VK_RETURN` |
| `tab` | 48 | `VK_TAB` |
| `escape` | 53 | `VK_ESCAPE` |
| `delete` (Backspace) | 51 | `VK_BACK` |
| `left` `right` `up` `down` | 123 124 126 125 | `VK_LEFT` `VK_RIGHT` `VK_UP` `VK_DOWN` |
| `fwddelete` | 117 | `VK_DELETE` |
| `home` `end` | 115 119 | `VK_HOME` `VK_END` |
| `pageup` `pagedown` | 116 121 | `VK_PRIOR` `VK_NEXT` |

Modifier mapping on Windows: `cmd` → Ctrl, `ctrl` → Ctrl, `opt` → Alt, `shift` → Shift. Some Mac text-editing keys mean something else on Windows and are translated (`shift` carries over, so ⇧⌘← is Shift+Home):

| Mac | Windows |
|---|---|
| `cmd+left` / `cmd+right` | Home / End |
| `cmd+up` / `cmd+down` | Ctrl+Home / Ctrl+End |
| `opt+left` / `opt+right` | Ctrl+← / Ctrl+→ |
| `opt+up` / `opt+down` | Ctrl+↑ / Ctrl+↓ (Alt+↑ means "move line" or "parent folder" in many apps) |
| `cmd+delete` | Shift+Home, then Backspace |
| `cmd+fwddelete` | Shift+End, then Delete |
| `opt+delete` | Ctrl+Backspace |
| `opt+fwddelete` | Ctrl+Delete |

`kbd:c:` carries one character: a grapheme cluster in Swift. The Windows receiver accepts a single code point and ignores longer clusters.

**Splitting edits.** A remote on Bluetooth splits a long `kbd:e:` so every piece fits one packet: the first piece carries the backspaces, later pieces have `n = 0`. Never split inside a character; if one character (a long emoji sequence) is itself too big, split it into its code points. See `KeyboardMessage.split(maxBytes:)`.

## Compatibility rules

- Receivers ignore anything they don't recognise.
- A new message gets a new prefix or a new name; existing strings never change meaning.
- ⌘-only shortcuts keep the bare `kbd:c:<char>` form so a 2.2.0 Mac still understands them.
