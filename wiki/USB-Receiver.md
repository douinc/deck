# USB Receiver

`UsbReceiver/` is firmware that turns a Seeed XIAO nRF52840 (or Sense) into a Deck receiver. The board plugs into a computer as a standard USB keyboard and mouse, so nothing is installed there and no Accessibility permission is needed. The phone connects to it over Bluetooth LE like any other receiver ([[Protocol]]) and lists it as `Deck USB XXXX`.

## Build and flash

Needs `arduino-cli`, `uv` and `just` on an Apple silicon Mac.

```bash
just setup-usb      # once: toolchain into build/arm-toolchain
just test-usb       # protocol and key map tests, on this machine
just flash-usb      # build and flash the connected board
just monitor-usb    # detected host, Bluetooth connections and their interval, queue
```

If flashing can't reach the board, double-tap its reset button and run `just flash-usb` again.

| LED | Meaning |
|---|---|
| Blue, blinking | Waiting for a phone |
| Green | Phone connected |
| Red | No computer recognised it (charger, or a power-only cable) |

## How it works

- `protocol.h` parses the wire strings and `keymap.h` turns them into HID keys. Both are plain C++ and tested on the host. `UsbReceiver.ino` holds USB, Bluetooth and the LED.
- **Host detection.** Apple systems first ask for the 2-byte header of each USB string; Windows and Linux ask for all of it. The firmware uses this to pick the Mac or the Windows key mapping. The linker flag in `just build-usb` (`--wrap=tud_descriptor_string_cb`) provides the hook, so a build from the Arduino IDE fails to link.
- The Bluetooth task answers keepalives and queues everything else; `loop()` types. A full queue slows the Bluetooth link down rather than losing text.
- **Latency.** The phone decides the Bluetooth connection interval. The firmware asks for 15 ms, the fastest iOS allows, and asks again every 5 seconds, up to 6 times, while the link is slower. `just monitor-usb` shows the interval in use. While a phone is connected the board advertises only every 417.5 ms and reserves 5 ms per connection event, so the radio is free for commands. Moves that queued up behind a key press are merged into one report.

## Limits

A USB keyboard and mouse sends key positions and relative motion, and can't see the screen:

- Text needs a US keyboard layout on the computer. Characters without a key there (Korean, accents, emoji) are typed as `?`.
- Snap to Buttons, its haptic tap and Spotlight do nothing. Other haptics come from the phone and still work.
- The computer applies its own pointer acceleration.
- Scrolling moves in wheel steps. On a Mac the direction assumes Natural Scrolling is on, the default.
- As with the other receivers, Bluetooth is not paired or encrypted: any phone in range with Deck can connect.
- The board still uses Seeed's USB vendor and product IDs. A product needs its own.
