# USB Receiver

`UsbReceiver/` is firmware that turns a Seeed XIAO nRF52840 (or Sense) into a Deck receiver. The board plugs into a computer as a standard USB keyboard and mouse, so nothing is installed there and no Accessibility permission is needed. The phone connects to it over Bluetooth LE like any other receiver ([[Protocol]]) and lists it as `Deck USB XXXX`. The last four characters come from the chip, so they never change; the phone apps can show a [name of your own](User-Guide#usb-receivers) instead.

The firmware and the [case](#case) are open source under the repository's [MIT license](https://github.com/douinc/deck/blob/main/LICENSE).

![The Deck USB receiver case, closed and open](https://raw.githubusercontent.com/douinc/deck/main/UsbReceiver/case/preview.png)

## What you need

| Part | Notes |
|---|---|
| Seeed Studio XIAO nRF52840 or XIAO nRF52840 Sense | Without pin headers, or it won't fit the case. The Sense's microphone and motion sensor are not used. The larger Plus boards don't fit |
| USB-C data cable | To the computer. Power-only cables light the red LED |
| Printed case | Two snap-together parts, about 5 cm³ of plastic. No screws or glue |

No soldering, battery or other parts.

## The board

| | |
|---|---|
| Chip | Nordic nRF52840: Bluetooth LE radio and USB device in one |
| Size | 20.96 × 17.78 mm, plus 1.53 mm of USB-C connector |
| USB | HID keyboard and mouse, plus a serial port for `just monitor-usb` and flashing |
| Power | 5 V from USB |
| Status LED | RGB, right of the connector with the connector pointing up. Active low |
| Reset button | Left of the connector. Press twice quickly for the bootloader |

Seeed publishes the design files: [KiCad project](https://files.seeedstudio.com/wiki/XIAO-BLE/Seeed-Studio-XIAO-nRF52840V1.1-KiCad-Project-260105.zip), [STEP model](https://files.seeedstudio.com/wiki/XIAO-BLE/seeed-studio-xiao-nrf52840-3d-model.zip), and [board documentation](https://wiki.seeedstudio.com/XIAO_BLE/). Those are Seeed's work under Seeed's terms, and this repository doesn't include them.

## Update

Plug the receiver into a computer with Deck 2.6.0 or later. Deck shows its firmware version and can update it in about ten seconds:

- **Mac:** **Settings → USB Receivers**. The menu bar menu also says when a plugged-in receiver has an update.
- **Windows:** the tray menu.

Deck carries the firmware it installs (`UsbReceiver/firmware/deck-usb.bin`). If an update is interrupted, the receiver waits for firmware and can be updated again from the same place. A new board works too: press its reset button twice quickly, and Deck offers to install the firmware, so the tools below are only needed to change it. Firmware before 1.1.0 always shows as 1.0.0 and doesn't tell its name.

## Build and flash

Needs `arduino-cli`, `uv` and `just` on an Apple silicon Mac.

```bash
just setup-usb      # once: toolchain into build/arm-toolchain
just test-usb       # protocol and key map tests, on this machine
just flash-usb      # build and flash the connected board
just monitor-usb    # detected host, Bluetooth connections and their interval, queue
```

The firmware has its own version, in `protocol.h`. Raise it with every change, run `just firmware` and commit the result: that is the copy the desktop apps install. `just release-check` reports it if you forget.

If flashing can't reach the board, open the case, double-tap the reset button and run `just flash-usb` again.

| LED | Meaning |
|---|---|
| Blue, blinking | Waiting for a phone |
| Green | Phone connected |
| Red | No computer recognised it (charger, or a power-only cable) |

## Case

`UsbReceiver/case/` holds the case, shaped like the Deck logo: three fanned cards, each lower than the one in front. The front card holds the board, the two behind it have triangular holes that save plastic, the back one sized for a keyring or carabiner up to 7 mm thick, and the DOU mark is underneath. It measures 42.86 × 37.11 × 7.96 mm closed. It is an original design, drawn from Seeed's board files.

> Not test-printed yet. The build script checks the fit against a model of the board, and the parts slice without supports, but print one and try it before making a batch.

| File | Contents |
|---|---|
| `deck-case.3mf` | Both parts, with the card borders and the DOU mark as separate parts for a second color |
| `deck-case-base.stl`, `deck-case-lid.stl` | The two parts, with 0.4 mm recesses for the borders and the mark |
| `deck-case-lid-border.stl`, `deck-case-base-borders.stl`, `deck-case-base-dou.stl` | The colored parts alone, filling those recesses |
| `build.py` | The source. Dimensions are constants at the top |
| `dou-lettermark.svg` | The DOU mark `build.py` puts on the underside |
| `render.py` | Makes `preview.png` with Blender |
| `web.py` | Makes `public/web/deck-case.json`, the model in the [3D view](https://deck.dou.so/#receiver) on the website (`public/web/deck-case.js`) |

**Print.** 0.4 mm nozzle, 0.2 mm layers, no supports, in the orientation of the files (outside faces down). PETG suits the clips better than PLA. Use white or another light color: the status LED shines through a 0.4 mm window in the lid. For two colors, open the 3MF and give `Card borders`, `DOU mark` and `Lid border` a blue filament. The printer then changes filament on the bottom layers of both parts and on the top layers of the two rear cards. For one color, print the two STLs; the borders and the mark become grooves. Use a plastic without carbon or metal, which blocks Bluetooth.

**Assemble.** Flash and test the board first. Lay it in the base, components up and connector in the opening, then press the lid on until both sides click. The lid only fits one way: the gap in its rim goes over the connector. To open it, lift the lid with a fingernail or a small flat screwdriver in the slot at the back, above the middle card.

**Change it.** Edit `build.py` and run `just case-usb` (needs `uv`). It stops if the board no longer fits, the clips don't catch or a border runs into a hole.

| If | Change |
|---|---|
| The lid is too tight or too loose | `FIT` |
| The clips don't hold, or are too hard to open | `BUMP` |
| The board rattles or doesn't drop in | `GAP`, `CLIP_DOWN` |
| Your cable's plug doesn't reach | `WALL` |
| You want another fan of cards, or none | `CARDS`, `CARD_W` |
| You want softer or tighter curves where the cards meet | `BLEND` |
| Your carabiner needs a bigger hole, or a stronger edge around it (changes both holes) | `LOOP_MARGIN` |
| You want your own mark underneath | `dou-lettermark.svg`, `DOU_W` |

## How it works

- `protocol.h` parses the wire strings and `keymap.h` turns them into HID keys. Both are plain C++ and tested on the host. `UsbReceiver.ino` holds USB, Bluetooth and the LED.
- **Host detection.** Apple systems first ask for the 2-byte header of each USB string; Windows and Linux ask for all of it. The firmware uses this to pick the Mac or the Windows key mapping. The linker flag in `just build-usb` (`--wrap=tud_descriptor_string_cb`) provides the hook, so a build from the Arduino IDE fails to link.
- **Version and name.** The version is the USB device version (`bcdDevice`, 1.1.0 is `0x0110`), and the keyboard interface is named `Deck USB XXXX`, so a desktop app can read both without opening the device.
- **Updating.** `MacApp/UsbReceivers/` and `WindowsApp/src/receiver.rs`, `src/win/usb.rs` open the serial port at 1200 baud, which restarts the board into its bootloader, and send the image with Nordic's serial DFU protocol, like `adafruit-nrfutil`.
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
