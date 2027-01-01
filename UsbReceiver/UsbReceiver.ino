// Deck USB receiver for the Seeed XIAO nRF52840 (and Sense).
//
// Plugs into any computer as a standard USB keyboard and mouse, with nothing
// to install there. To the phone it is one more Deck receiver: the same
// Bluetooth LE service as the Mac and Windows apps (wiki/Protocol.md).
//
// Build with `just build-usb` (it adds a linker flag host detection needs).
//
// LED: blue blinking = waiting for a phone, green = phone connected,
//      red = not recognised by a computer (charger, or a power-only cable).

#include <Adafruit_TinyUSB.h>
#include <bluefruit.h>

#include "keymap.h"
#include "protocol.h"

using namespace deck;

#define TEXT_(x) #x
#define TEXT(x) TEXT_(x)
// The desktop apps find the version of the firmware they carry by this text.
static const char kVersionText[] =
    "DECK-USB-FIRMWARE " TEXT(DECK_FIRMWARE_MAJOR) "." TEXT(DECK_FIRMWARE_MINOR) "." TEXT(DECK_FIRMWARE_PATCH);
static_assert(DECK_FIRMWARE_MINOR <= 9 && DECK_FIRMWARE_PATCH <= 9, "USB has one digit for each");

// MARK: - USB

enum { REPORT_KEYBOARD = 1, REPORT_MOUSE };

static const uint8_t kReportDescriptor[] = {
    TUD_HID_REPORT_DESC_KEYBOARD(HID_REPORT_ID(REPORT_KEYBOARD)),
    // Mouse: 3 buttons, 16-bit x/y (so a fast sweep is one report), wheel, pan
    0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x85, REPORT_MOUSE, 0x09, 0x01, 0xA1, 0x00,
    0x05, 0x09, 0x19, 0x01, 0x29, 0x03, 0x15, 0x00, 0x25, 0x01, 0x95, 0x03, 0x75, 0x01, 0x81, 0x02,
    0x95, 0x01, 0x75, 0x05, 0x81, 0x03,
    0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x16, 0x01, 0x80, 0x26, 0xFF, 0x7F, 0x75, 0x10, 0x95, 0x02, 0x81, 0x06,
    0x09, 0x38, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x01, 0x81, 0x06,
    0x05, 0x0C, 0x0A, 0x38, 0x02, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x01, 0x81, 0x06,
    0xC0, 0xC0};

struct __attribute__((packed)) MouseReport {
  uint8_t buttons;
  int16_t x, y;
  int8_t wheel, pan;
};

// Declares a US layout, so macOS doesn't open Keyboard Setup Assistant.
class DeckHid : public Adafruit_USBD_HID {
 public:
  uint16_t getInterfaceDescriptor(uint8_t itf, uint8_t *buf, uint16_t size) override {
    const uint16_t len = Adafruit_USBD_HID::getInterfaceDescriptor(itf, buf, size);
    if (buf && len > 13) buf[13] = HID_LOCAL_US;  // bCountryCode, after the 9-byte interface descriptor
    return len;
  }
};

static DeckHid hid;

// MARK: - Host detection
// Apple systems read each USB string's 2-byte header before the whole string;
// Windows and Linux ask for it all at once. The setup packet stays in the USB
// peripheral's registers while TinyUSB asks for the string.

static volatile bool askedForHeader = false;

extern "C" uint16_t const *__real_tud_descriptor_string_cb(uint8_t index, uint16_t langid);
extern "C" uint16_t const *__wrap_tud_descriptor_string_cb(uint8_t index, uint16_t langid) {
  if (NRF_USBD->WLENGTHH == 0 && NRF_USBD->WLENGTHL == 2) askedForHeader = true;
  return __real_tud_descriptor_string_cb(index, langid);
}

static Host host() { return askedForHeader ? Host::Apple : Host::Pc; }

// MARK: - HID output (loop task only)

static bool sendReport(uint8_t id, const void *report, uint8_t len) {
  if (TinyUSBDevice.suspended()) TinyUSBDevice.remoteWakeup();
  for (uint32_t start = millis(); !hid.ready();) {
    if (!TinyUSBDevice.mounted() || millis() - start > 500) return false;
    delay(1);
  }
  return hid.sendReport(id, report, len);
}

static void press(Stroke stroke, uint32_t holdMs) {
  // Keys need a gap between them. Waiting for it here, not after the release,
  // lets the cursor move meanwhile.
  static uint32_t releasedAt = 0;
  static uint32_t gapMs = 0;
  if (!stroke.key) return;
  while (millis() - releasedAt < gapMs) delay(1);
  hid_keyboard_report_t report = {};
  // Modifiers go down first and up last, like fingers would.
  if (stroke.mods) {
    report.modifier = stroke.mods;
    sendReport(REPORT_KEYBOARD, &report, sizeof(report));
  }
  report.modifier = stroke.mods;
  report.keycode[0] = stroke.key;
  sendReport(REPORT_KEYBOARD, &report, sizeof(report));
  delay(holdMs);
  if (stroke.mods) {
    report.keycode[0] = 0;
    sendReport(REPORT_KEYBOARD, &report, sizeof(report));
  }
  report = hid_keyboard_report_t();
  sendReport(REPORT_KEYBOARD, &report, sizeof(report));
  releasedAt = millis();
  gapMs = holdMs;
}

static const uint32_t kKeyHoldMs = 10;
static const uint32_t kTypingHoldMs = 3;

static Accumulator motion;
static Accumulator scrolling;

// The left button during a drag. Every mouse report repeats the buttons.
static bool dragging = false;
static uint32_t dragHeardAt = 0;

static void setDragging(bool on) {
  if (on) dragHeardAt = millis();
  if (on == dragging) return;
  MouseReport report = {};
  report.buttons = on ? 1 : 0;
  const bool sent = sendReport(REPORT_MOUSE, &report, sizeof(report));
  // If letting go didn't get through, stay in the drag: its timeout tries again
  dragging = on ? sent : !sent && TinyUSBDevice.mounted();
}

static void act(const Message &m) {
  switch (m.kind) {
    case Kind::Next: case Kind::Previous: case Kind::Start: case Kind::End: case Kind::Black:
      press(slideStroke(m.kind, host()), kKeyHoldMs);
      break;

    case Kind::Move: {
      MouseReport report = {};
      report.buttons = dragging ? 1 : 0;
      int16_t x, y;
      motion.add(m.dx, m.dy, x, y);
      report.x = x;
      report.y = y;
      if (x || y) sendReport(REPORT_MOUSE, &report, sizeof(report));
      break;
    }
    case Kind::Press:
      setDragging(true);
      break;
    case Kind::Hold:
      if (dragging) dragHeardAt = millis();
      break;
    case Kind::Release:
      setDragging(false);
      break;
    case Kind::Click: case Kind::RightClick: {
      setDragging(false);
      MouseReport report = {};
      report.buttons = m.kind == Kind::RightClick ? 2 : 1;
      sendReport(REPORT_MOUSE, &report, sizeof(report));
      delay(kKeyHoldMs);
      report.buttons = 0;
      sendReport(REPORT_MOUSE, &report, sizeof(report));
      break;
    }
    case Kind::Scroll: {
      float wheel, pan;
      int16_t stepWheel, stepPan;
      scrollNotches(m.dx, m.dy, host(), wheel, pan);
      scrolling.add(pan, wheel, stepPan, stepWheel);
      MouseReport report = {};
      report.buttons = dragging ? 1 : 0;
      report.wheel = constrain(stepWheel, -127, 127);
      report.pan = constrain(stepPan, -127, 127);
      if (report.wheel || report.pan) sendReport(REPORT_MOUSE, &report, sizeof(report));
      break;
    }

    case Kind::Edit: {
      for (uint32_t i = 0; i < m.deletes && TinyUSBDevice.mounted(); i++) press({0, kKeyBackspace}, kTypingHoldMs);
      TextReader text(m.text, m.textLen);
      for (char c; TinyUSBDevice.mounted() && text.next(c);) press(asciiStroke(c), kTypingHoldMs);
      break;
    }
    case Kind::Key: {
      Stroke strokes[2];
      const int count = keyStrokes(m.key, m.mods, host(), strokes);
      for (int i = 0; i < count; i++) press(strokes[i], kKeyHoldMs);
      break;
    }
    case Kind::Shortcut:
      press(shortcutStroke(m.ch, m.mods, host()), kKeyHoldMs);
      break;

    default:
      break;
  }
}

// MARK: - Bluetooth

static const uint16_t kMaxMessage = 244;  // MTU 247 - 3
static const uint8_t kMaxRemotes = 2;     // One in use, one free for a phone reading the name

// 128-bit UUIDs, least significant byte first.
static const uint8_t kServiceUuid[] = {0x7A, 0x77, 0xC6, 0xB7, 0x0F, 0x1F, 0xC1, 0xB0,
                                       0x73, 0x44, 0x3F, 0xEC, 0xDD, 0x5A, 0x85, 0x5B};
static const uint8_t kCommandUuid[] = {0xB2, 0x05, 0x11, 0xE0, 0x37, 0x31, 0x36, 0xAF,
                                       0x49, 0x46, 0x0F, 0x12, 0x42, 0x5B, 0x2B, 0x23};
static const uint8_t kAckUuid[] = {0xF3, 0xB3, 0xDC, 0x05, 0x28, 0x5A, 0x51, 0x8C,
                                   0x86, 0x48, 0x88, 0xDD, 0x1C, 0xFB, 0xF8, 0x5A};
static const uint8_t kNameUuid[] = {0x69, 0xFC, 0x06, 0xAA, 0x6C, 0x69, 0xE1, 0x84,
                                    0x3C, 0x41, 0x02, 0x1A, 0x88, 0x86, 0x61, 0xFB};

static BLEService service(kServiceUuid);
static BLECharacteristic command(kCommandUuid);
static BLECharacteristic ack(kAckUuid);
static BLECharacteristic nameChr(kNameUuid);

struct Packet {
  uint8_t len;
  char data[kMaxMessage];
};
static QueueHandle_t packets;

struct Remote {
  volatile bool connected;
  volatile bool active;  // Has sent something, so it isn't just reading the name
  volatile uint32_t lastHeard;
  volatile uint16_t interval;  // Connection interval, in 1.25 ms units
  volatile uint32_t askedAt;   // When a faster interval was last requested
  volatile uint8_t asks;
};
static Remote remotes[BLE_MAX_CONNECTION];

// The phone decides the connection interval, and may turn a request down or
// be busy setting up the link: ask again a few times until it is short enough.
static const uint16_t kFastInterval = 12;  // 15 ms, the fastest iOS allows
static const uint32_t kAskAgainMs = 5000;
static const uint8_t kMaxAsks = 6;

static void askForFastLink(uint16_t conn) {
  const ble_gap_conn_params_t params = {kFastInterval, kFastInterval, BLE_GAP_CONN_SLAVE_LATENCY,
                                        BLE_GAP_CONN_SUPERVISION_TIMEOUT_MS / 10};
  remotes[conn].askedAt = millis();
  remotes[conn].asks++;
  sd_ble_gap_conn_param_update(conn, &params);
}

// Runs on the Bluetooth task.
static void onBluetoothEvent(ble_evt_t *event) {
  const ble_gap_evt_t &gap = event->evt.gap_evt;
  const ble_gap_conn_params_t *params = nullptr;
  if (event->header.evt_id == BLE_GAP_EVT_CONNECTED) params = &gap.params.connected.conn_params;
  if (event->header.evt_id == BLE_GAP_EVT_CONN_PARAM_UPDATE) params = &gap.params.conn_param_update.conn_params;
  if (params && gap.conn_handle < BLE_MAX_CONNECTION) remotes[gap.conn_handle].interval = params->max_conn_interval;
}

// Advertising shares the radio with the connections. While a phone is
// connected, advertise rarely, so it seldom gets in the way of a command.
static void advertise() {
  const uint8_t connected = Bluefruit.connected();
  Bluefruit.Advertising.stop();
  if (connected >= kMaxRemotes) return;
  if (connected) {
    Bluefruit.Advertising.setInterval(668, 668);  // 417.5 ms
  } else {
    Bluefruit.Advertising.setInterval(32, 160);  // 20 ms, then 100 ms: USB powered, so stay easy to find
  }
  Bluefruit.Advertising.start(0);
}

// Runs on the Bluetooth task: answers keepalives at once, even while a long
// text is being typed, and leaves the rest to loop().
static void onWrite(uint16_t conn, BLECharacteristic *, uint8_t *data, uint16_t len) {
  if (conn >= BLE_MAX_CONNECTION || !len || len > kMaxMessage) return;
  remotes[conn].lastHeard = millis();
  remotes[conn].active = true;

  const Kind kind = parse(reinterpret_cast<char *>(data), len).kind;
  if (kind == Kind::Release && ack.notifyEnabled(conn)) ack.notify(conn, kCanDrag, strlen(kCanDrag));
  if (kind == Kind::Keepalive) {
    if (ack.notifyEnabled(conn)) ack.notify(conn, kKeepaliveAck, strlen(kKeepaliveAck));
    return;
  }
  Packet packet;
  packet.len = len;
  memcpy(packet.data, data, len);
  // A full queue holds up the Bluetooth link instead of losing text.
  xQueueSend(packets, &packet, portMAX_DELAY);
}

static void onConnect(uint16_t conn) {
  if (conn >= BLE_MAX_CONNECTION) return;
  remotes[conn].lastHeard = millis();
  remotes[conn].active = false;
  remotes[conn].connected = true;
  remotes[conn].asks = 0;
  askForFastLink(conn);
  advertise();  // It stops on each connection; stay visible while there's room
}

static void onDisconnect(uint16_t conn, uint8_t) {
  if (conn < BLE_MAX_CONNECTION) remotes[conn].connected = remotes[conn].active = false;
  advertise();
}

// The remote lists receivers by this name, so two boards need two names.
static char name[16];

static void startBluetooth() {
  Bluefruit.autoConnLed(false);
  // Full-size packets, but only 5 ms of radio time reserved per connection
  // event (4 x 1.25 ms), which fits two phones and advertising in 15 ms.
  Bluefruit.configPrphConn(kMaxMessage + 3, 4, 3, BLE_GATTC_WRITE_CMD_TX_QUEUE_SIZE_DEFAULT);
  if (!Bluefruit.begin(kMaxRemotes)) {
    // Out of SoftDevice memory: a build problem. Fast red blink.
    for (bool on = true;; on = !on) {
      digitalWrite(LED_RED, on ? LOW : HIGH);
      delay(100);
    }
  }
  Bluefruit.setName("Deck");
  Bluefruit.setTxPower(4);
  Bluefruit.setEventCallback(onBluetoothEvent);
  Bluefruit.Periph.setConnectCallback(onConnect);
  Bluefruit.Periph.setDisconnectCallback(onDisconnect);

  service.begin();
  command.setProperties(CHR_PROPS_WRITE | CHR_PROPS_WRITE_WO_RESP);
  command.setPermission(SECMODE_NO_ACCESS, SECMODE_OPEN);
  command.setMaxLen(kMaxMessage);
  command.setWriteCallback(onWrite, false);
  command.begin();
  ack.setProperties(CHR_PROPS_NOTIFY);
  ack.setPermission(SECMODE_OPEN, SECMODE_NO_ACCESS);
  ack.setMaxLen(20);
  ack.begin();
  nameChr.setProperties(CHR_PROPS_READ);
  nameChr.setPermission(SECMODE_OPEN, SECMODE_NO_ACCESS);
  nameChr.setMaxLen(sizeof(name));
  nameChr.begin();
  nameChr.write(name);

  Bluefruit.Advertising.addFlags(BLE_GAP_ADV_FLAGS_LE_ONLY_GENERAL_DISC_MODE);
  Bluefruit.Advertising.addService(service);
  Bluefruit.Advertising.addName();
  Bluefruit.Advertising.restartOnDisconnect(false);  // onDisconnect does
  Bluefruit.Advertising.setFastTimeout(30);
  advertise();
}

// MARK: - Main

static void updateLeds() {
  bool active = false;
  for (const Remote &r : remotes) active |= r.active;
  const bool mounted = TinyUSBDevice.mounted();
  // The XIAO's LEDs light when driven low.
  digitalWrite(LED_RED, mounted ? HIGH : LOW);
  digitalWrite(LED_GREEN, mounted && active ? LOW : HIGH);
  digitalWrite(LED_BLUE, mounted && !active && millis() % 1000 < 100 ? LOW : HIGH);
}

static void dropSilentRemotes() {
  for (uint16_t conn = 0; conn < BLE_MAX_CONNECTION; conn++) {
    Remote &r = remotes[conn];
    // Signed: the Bluetooth task may update lastHeard after millis() is read.
    if (r.connected && static_cast<int32_t>(millis() - r.lastHeard) > static_cast<int32_t>(kStaleTimeoutMs)) {
      r.lastHeard = millis();
      Bluefruit.disconnect(conn);
    }
  }
}

static void keepLinksFast() {
  for (uint16_t conn = 0; conn < BLE_MAX_CONNECTION; conn++) {
    Remote &r = remotes[conn];
    if (!r.connected) continue;
    if (r.interval <= kFastInterval) {
      r.asks = 0;
    } else if (r.asks < kMaxAsks && static_cast<int32_t>(millis() - r.askedAt) > static_cast<int32_t>(kAskAgainMs)) {
      askForFastLink(conn);
    }
  }
}

// Status for `just monitor-usb`. Never prints what is typed.
static void logStatus() {
  static uint32_t last = 0;
  if (millis() - last < 2000) return;
  last = millis();
  if (!Serial) return;
  Serial.println(kVersionText);
  Serial.printf("host=%s bluetooth=%u queued=%u\n", host() == Host::Apple ? "apple" : "pc",
                static_cast<unsigned>(Bluefruit.connected()), static_cast<unsigned>(uxQueueMessagesWaiting(packets)));
  for (uint16_t conn = 0; conn < BLE_MAX_CONNECTION; conn++) {
    const Remote &r = remotes[conn];
    if (!r.connected) continue;
    const unsigned hundredths = r.interval * 125u;
    Serial.printf("  phone %u: interval=%u.%02u ms, asks=%u\n", static_cast<unsigned>(conn), hundredths / 100,
                  hundredths % 100, static_cast<unsigned>(r.asks));
  }
}

void setup() {
  const uint8_t leds[] = {LED_RED, LED_GREEN, LED_BLUE};
  for (uint8_t pin : leds) {
    pinMode(pin, OUTPUT);
    digitalWrite(pin, HIGH);
  }
  packets = xQueueCreate(64, sizeof(Packet));

  TinyUSBDevice.setManufacturerDescriptor("DOU Inc.");
  TinyUSBDevice.setProductDescriptor("Deck USB Receiver");
  TinyUSBDevice.setDeviceVersion(DECK_FIRMWARE_MAJOR << 8 | DECK_FIRMWARE_MINOR << 4 | DECK_FIRMWARE_PATCH);
  // Also the keyboard's USB name, so a computer can tell which receiver this is
  snprintf(name, sizeof(name), "Deck USB %04X", static_cast<unsigned>(NRF_FICR->DEVICEADDR[0] & 0xFFFF));
  hid.setStringDescriptor(name);
  hid.setPollInterval(1);
  hid.setReportDescriptor(kReportDescriptor, sizeof(kReportDescriptor));
  hid.begin();
  Serial.begin(115200);
  // The core has already joined the bus as a serial port only: rejoin, so
  // the computer sees the keyboard and mouse.
  TinyUSBDevice.detach();
  delay(50);
  askedForHeader = false;
  TinyUSBDevice.attach();

  startBluetooth();
}

void loop() {
  Packet packet;
  if (xQueueReceive(packets, &packet, pdMS_TO_TICKS(20)) == pdTRUE) {
    Message message = parse(packet.data, packet.len);
    static Packet next;
    while (xQueuePeek(packets, &next, 0) == pdTRUE && mergeMotion(message, parse(next.data, next.len)))
      xQueueReceive(packets, &next, 0);
    act(message);
  } else if (dragging && millis() - dragHeardAt > kDragTimeoutMs) {
    // Only with an empty queue: a heartbeat may still be waiting in it
    setDragging(false);
  }

  // Moved to another computer without losing power (a KVM switch): look again.
  static bool wasMounted = false;
  const bool mounted = TinyUSBDevice.mounted();
  if (wasMounted && !mounted) askedForHeader = false;
  wasMounted = mounted;

  dropSilentRemotes();
  keepLinksFast();
  updateLeds();
  logStatus();
}
