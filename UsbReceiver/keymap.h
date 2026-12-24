// Remote messages → USB HID key presses and mouse steps, per host system.
//
// Plain C++11 with no Arduino dependency (tests/test.cpp). The PC column
// follows WindowsApp/src/keymap.rs and wiki/Protocol.md.
#pragma once

#include "protocol.h"

namespace deck {

// What the board is plugged into. Apple: macOS, iPadOS. Pc: everything else.
enum class Host : uint8_t { Apple, Pc };

enum HidMod : uint8_t { kCtrl = 0x01, kShift = 0x02, kAlt = 0x04, kGui = 0x08 };

// HID usage IDs, keyboard page. Letters are 0x04 + index.
enum HidKey : uint8_t {
  kKeyB = 0x05, kKeyReturn = 0x28, kKeyEscape = 0x29, kKeyBackspace = 0x2A, kKeyTab = 0x2B, kKeySpace = 0x2C,
  kKeyF5 = 0x3E, kKeyHome = 0x4A, kKeyPageUp = 0x4B, kKeyDelete = 0x4C, kKeyEnd = 0x4D, kKeyPageDown = 0x4E,
  kKeyRight = 0x4F, kKeyLeft = 0x50, kKeyDown = 0x51, kKeyUp = 0x52,
};

struct Stroke {
  uint8_t mods;
  uint8_t key;  // 0: no key
};

inline Stroke slideStroke(Kind kind, Host host) {
  switch (kind) {
    case Kind::Next: return {0, kKeyRight};
    case Kind::Previous: return {0, kKeyLeft};
    // PowerPoint on Windows starts with F5; Return does nothing there.
    case Kind::Start: return {0, host == Host::Apple ? kKeyReturn : kKeyF5};
    case Kind::End: return {0, kKeyEscape};
    case Kind::Black: return {0, kKeyB};
    default: return {0, 0};
  }
}

inline uint8_t hidMods(const Mods &m, Host host) {
  uint8_t out = 0;
  if (m.ctrl) out |= kCtrl;
  if (m.opt) out |= kAlt;
  if (m.shift) out |= kShift;
  if (m.cmd) out |= host == Host::Apple ? kGui : kCtrl;
  return out;
}

// `kbd:k:` → one or two strokes. Returns how many were written to `out`.
inline int keyStrokes(KeyName key, const Mods &m, Host host, Stroke out[2]) {
  if (host == Host::Pc) {
    const uint8_t keep = (m.ctrl ? kCtrl : 0) | (m.shift ? kShift : 0);
    const uint8_t withCtrl = keep | kCtrl;
    if (m.cmd) {
      switch (key) {
        case KeyName::Left: out[0] = {keep, kKeyHome}; return 1;
        case KeyName::Right: out[0] = {keep, kKeyEnd}; return 1;
        case KeyName::Up: out[0] = {withCtrl, kKeyHome}; return 1;
        case KeyName::Down: out[0] = {withCtrl, kKeyEnd}; return 1;
        case KeyName::Delete: out[0] = {kShift, kKeyHome}; out[1] = {0, kKeyBackspace}; return 2;
        case KeyName::ForwardDelete: out[0] = {kShift, kKeyEnd}; out[1] = {0, kKeyDelete}; return 2;
        default: break;
      }
    }
    if (m.opt) {
      switch (key) {
        case KeyName::Left: out[0] = {withCtrl, kKeyLeft}; return 1;
        case KeyName::Right: out[0] = {withCtrl, kKeyRight}; return 1;
        case KeyName::Up: out[0] = {withCtrl, kKeyUp}; return 1;
        case KeyName::Down: out[0] = {withCtrl, kKeyDown}; return 1;
        case KeyName::Delete: out[0] = {withCtrl, kKeyBackspace}; return 1;
        case KeyName::ForwardDelete: out[0] = {withCtrl, kKeyDelete}; return 1;
        default: break;
      }
    }
  }
  // In KeyName order.
  static const uint8_t keys[] = {kKeyReturn, kKeyTab, kKeyEscape, kKeyBackspace, kKeyLeft, kKeyRight, kKeyUp,
                                 kKeyDown, kKeyDelete, kKeyHome, kKeyEnd, kKeyPageUp, kKeyPageDown};
  out[0] = {hidMods(m, host), keys[static_cast<uint8_t>(key)]};
  return 1;
}

// Printable ASCII, tab and newline on a US layout. A USB keyboard sends key
// positions, not characters, so the host must be on a US-like layout.
inline Stroke asciiStroke(char c) {
  if (c >= 'a' && c <= 'z') return {0, static_cast<uint8_t>(0x04 + c - 'a')};
  if (c >= 'A' && c <= 'Z') return {kShift, static_cast<uint8_t>(0x04 + c - 'A')};
  if (c >= '1' && c <= '9') return {0, static_cast<uint8_t>(0x1E + c - '1')};
  switch (c) {
    case '0': return {0, 0x27};
    case '\n': return {0, kKeyReturn};
    case '\t': return {0, kKeyTab};
    case ' ': return {0, kKeySpace};
    default: break;
  }
  // Usage IDs 0x2D–0x38, then the shifted number row 0x1E–0x27.
  static const char plain[] = "-=[]\\\x01;'`,./";
  static const char shifted[] = "_+{}|\x01:\"~<>?";
  static const char row[] = "!@#$%^&*()";
  if (c > ' ') {
    if (const char *p = strchr(plain, c)) return {0, static_cast<uint8_t>(0x2D + (p - plain))};
    if (const char *p = strchr(shifted, c)) return {kShift, static_cast<uint8_t>(0x2D + (p - shifted))};
    if (const char *p = strchr(row, c)) return {kShift, static_cast<uint8_t>(0x1E + (p - row))};
  }
  return {0, 0};
}

inline Stroke shortcutStroke(char ch, const Mods &m, Host host) {
  // ⌘Z is written with either case; only an explicit shift+ means Shift.
  if (ch >= 'A' && ch <= 'Z') ch += 'a' - 'A';
  Stroke s = asciiStroke(ch);
  s.mods |= hidMods(m, host);
  return s;
}

// Reads typed text one character at a time. Phones "smarten" punctuation, so
// that is mapped back to ASCII; other characters no key can produce become
// one '?' each, which keeps the remote's later backspace counts right.
class TextReader {
 public:
  TextReader(const char *text, size_t len) : p_(text), end_(text + len), joined_(false), flag_(false) {}

  // The next ASCII character to type, or false at the end.
  bool next(char &out) {
    while (p_ < end_) {
      const uint32_t c = decode();
      if (c == '\r') {
        if (p_ < end_ && *p_ == '\n') p_++;
        out = '\n';
        return plain();
      }
      if (c == '\n' || c == 0x0B || c == 0x0C || c == 0x85 || c == 0x2028 || c == 0x2029) {
        out = '\n';
        return plain();
      }
      if (c == '\t' || (c >= ' ' && c <= '~')) {
        out = static_cast<char>(c);
        return plain();
      }
      if (c < 0x20 || c == 0x7F) continue;
      if (c == 0x200D) {  // Joins the next code point into the same emoji
        joined_ = true;
        continue;
      }
      if (extends(c)) continue;
      if (joined_) {
        joined_ = false;
        continue;
      }
      const bool regional = c >= 0x1F1E6 && c <= 0x1F1FF;
      if (regional && flag_) {  // Second half of a flag
        flag_ = false;
        continue;
      }
      flag_ = regional;
      out = replacement(c);
      return true;
    }
    return false;
  }

 private:
  bool plain() {
    joined_ = flag_ = false;
    return true;
  }

  // Combining marks, variation selectors, keycap, skin tones and tags.
  static bool extends(uint32_t c) {
    return (c >= 0x300 && c <= 0x36F) || (c >= 0xFE00 && c <= 0xFE0F) || c == 0x20E3 ||
           (c >= 0x1F3FB && c <= 0x1F3FF) || (c >= 0xE0020 && c <= 0xE007F);
  }

  static char replacement(uint32_t c) {
    switch (c) {
      case 0x2018: case 0x2019: return '\'';
      case 0x201C: case 0x201D: return '"';
      case 0x2013: case 0x2014: return '-';
      case 0x2022: return '*';
      case 0xA0: return ' ';
      default: return '?';
    }
  }

  uint32_t decode() {
    const uint8_t lead = static_cast<uint8_t>(*p_++);
    int more = lead >= 0xF0 ? 3 : lead >= 0xE0 ? 2 : lead >= 0xC0 ? 1 : 0;
    if (lead < 0x80) return lead;
    uint32_t c = more == 3 ? lead & 0x07 : more == 2 ? lead & 0x0F : lead & 0x1F;
    if (!more) return 0xFFFD;
    while (more-- > 0) {
      if (p_ >= end_ || (*p_ & 0xC0) != 0x80) return 0xFFFD;
      c = (c << 6) | (*p_++ & 0x3F);
    }
    return c;
  }

  const char *p_;
  const char *end_;
  bool joined_, flag_;
};

// Carries the fraction between steps, so slow motion doesn't round to zero.
struct Accumulator {
  float x, y;

  void add(float dx, float dy, int16_t &stepX, int16_t &stepY) {
    x += dx;
    y += dy;
    stepX = static_cast<int16_t>(x);
    stepY = static_cast<int16_t>(y);
    x -= stepX;
    y -= stepY;
  }
};

// Finger travel per wheel notch. A Mac scrolls about a line for a slow notch
// and speeds up from there; Windows jumps three lines.
inline float pointsPerNotch(Host host) { return host == Host::Apple ? 12.0f : 60.0f; }

// Scroll points → (wheel, pan) notches. The remote asks for the content to
// follow the finger: on a PC that is wheel up (+) for content moving down. A
// Mac reverses wheels while Natural Scrolling is on, its default.
inline void scrollNotches(float dx, float dy, Host host, float &wheel, float &pan) {
  const float sign = host == Host::Apple ? -1.0f : 1.0f;
  wheel = sign * dy / pointsPerNotch(host);
  pan = -sign * dx / pointsPerNotch(host);
}

}  // namespace deck
