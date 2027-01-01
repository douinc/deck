// The Deck wire protocol (wiki/Protocol.md), decoded.
//
// Plain C++11 with no Arduino dependency, so tests/test.cpp runs on any host.
// Port of WindowsApp/src/protocol.rs; keep the two in step. Anything
// unrecognised parses to Kind::None and is ignored, which is how old
// receivers stay compatible with new remotes.
#pragma once

#include <stddef.h>
#include <stdint.h>
#include <string.h>

namespace deck {

static const char *const kKeepaliveAck = "keepalive_ack";
// The firmware's own version: raise it with every change here, then run `just firmware`.
// The computer sees it as the USB device version, so each part is at most 9.
// Everything before 1.1.0 reports 1.0.0.
#define DECK_FIRMWARE_MAJOR 1
#define DECK_FIRMWARE_MINOR 1
#define DECK_FIRMWARE_PATCH 0

static const char *const kCanDrag = "ptr:candrag";  // Answers every ptr:up
static const uint32_t kDragTimeoutMs = 2000;    // Without ptr:hold for this long, let go
static const uint32_t kStaleTimeoutMs = 15000;  // A remote silent this long is dropped
static const uint32_t kMaxDelete = 500;         // One message can't wipe a document

enum class Kind : uint8_t {
  None, Next, Previous, Start, End, Black, Keepalive, Hello,
  Move, Click, RightClick, Press, Hold, Release, Scroll,
  // Valid messages a USB mouse and keyboard has no way to act on
  // (spotlight, snap, keyboard session).
  Unsupported,
  Edit, Key, Shortcut,
};

enum class KeyName : uint8_t {
  Return, Tab, Escape, Delete, Left, Right, Up, Down,
  ForwardDelete, Home, End, PageUp, PageDown,
};

struct Mods {
  bool ctrl, opt, shift, cmd;
};

struct Message {
  Kind kind;
  float dx, dy;         // Move, Scroll
  uint32_t deletes;     // Edit, already capped
  const char *text;     // Edit: points into the parsed buffer
  size_t textLen;
  KeyName key;          // Key
  char ch;              // Shortcut, printable ASCII or space
  Mods mods;            // Key, Shortcut
};

struct Slice {
  const char *p;
  size_t n;

  bool is(const char *s) const { return n == strlen(s) && memcmp(p, s, n) == 0; }
  bool starts(const char *s) const { return n >= strlen(s) && memcmp(p, s, strlen(s)) == 0; }
  bool take(const char *prefix) {
    if (!starts(prefix)) return false;
    p += strlen(prefix);
    n -= strlen(prefix);
    return true;
  }
};

inline bool isDigit(char c) { return c >= '0' && c <= '9'; }

// `-?\d+(\.\d+)?`, always with `.` whatever the locale.
inline bool parseNumber(Slice &s, float &out) {
  bool negative = s.take("-");
  if (!s.n || !isDigit(*s.p)) return false;
  float value = 0;
  for (; s.n && isDigit(*s.p); s.p++, s.n--) value = value * 10 + (*s.p - '0');
  if (s.take(".")) {
    if (!s.n || !isDigit(*s.p)) return false;
    float place = 0.1f;
    for (; s.n && isDigit(*s.p); s.p++, s.n--, place /= 10) value += (*s.p - '0') * place;
  }
  // Keeps later float → int conversions defined, whatever a remote sends.
  if (value > 30000) value = 30000;
  out = negative ? -value : value;
  return true;
}

inline bool parsePair(Slice s, Message &m) {
  return parseNumber(s, m.dx) && s.take(",") && parseNumber(s, m.dy) && s.n == 0;
}

// Reads modifier marks in any order, always leaving at least one character.
inline Mods parseMods(Slice &s) {
  Mods m = {false, false, false, false};
  struct Mark { const char *text; bool *flag; };
  const Mark marks[] = {{"ctrl+", &m.ctrl}, {"opt+", &m.opt}, {"shift+", &m.shift}, {"cmd+", &m.cmd}};
  for (bool found = true; found;) {
    found = false;
    for (const Mark &mark : marks) {
      if (!*mark.flag && s.n > strlen(mark.text) && s.take(mark.text)) {
        *mark.flag = true;
        found = true;
      }
    }
  }
  return m;
}

inline bool parseKeyName(const Slice &s, KeyName &out) {
  static const char *const names[] = {"return", "tab", "escape", "delete", "left", "right", "up", "down",
                                      "fwddelete", "home", "end", "pageup", "pagedown"};
  for (uint8_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
    if (s.is(names[i])) {
      out = static_cast<KeyName>(i);
      return true;
    }
  }
  return false;
}

inline Kind parseKeyboard(Slice s, Message &m) {
  if (s.is("s:1") || s.is("s:0")) return Kind::Unsupported;
  if (s.take("e:")) {
    if (!s.n || !isDigit(*s.p)) return Kind::None;
    for (; s.n && isDigit(*s.p); s.p++, s.n--) {
      if (m.deletes < kMaxDelete) m.deletes = m.deletes * 10 + (*s.p - '0');
    }
    if (m.deletes > kMaxDelete) m.deletes = kMaxDelete;
    // The text may itself contain colons: split on the first one only.
    if (!s.take(":")) return Kind::None;
    m.text = s.p;
    m.textLen = s.n;
    return Kind::Edit;
  }
  if (s.take("k:")) {
    m.mods = parseMods(s);
    return parseKeyName(s, m.key) ? Kind::Key : Kind::None;
  }
  if (s.take("c:")) {
    m.mods = parseMods(s);
    if (s.n != 1 || *s.p < ' ' || *s.p > '~') return Kind::None;
    m.ch = *s.p;
    // A bare character means ⌘ (the 2.2.0 form).
    if (!m.mods.ctrl && !m.mods.opt && !m.mods.shift) m.mods.cmd = true;
    return Kind::Shortcut;
  }
  return Kind::None;
}

inline Message parse(const char *data, size_t len) {
  Message m;
  memset(&m, 0, sizeof(m));
  Slice s = {data, len};
  if (s.is("next")) m.kind = Kind::Next;
  else if (s.is("previous")) m.kind = Kind::Previous;
  else if (s.is("start")) m.kind = Kind::Start;
  else if (s.is("end")) m.kind = Kind::End;
  else if (s.is("black")) m.kind = Kind::Black;
  else if (s.is("keepalive")) m.kind = Kind::Keepalive;
  else if (s.take("hello:")) m.kind = s.n ? Kind::Hello : Kind::None;
  else if (s.is("ptr:click")) m.kind = Kind::Click;
  else if (s.is("ptr:rclick")) m.kind = Kind::RightClick;
  else if (s.is("ptr:down")) m.kind = Kind::Press;
  else if (s.is("ptr:hold")) m.kind = Kind::Hold;
  else if (s.is("ptr:up")) m.kind = Kind::Release;
  else if (s.take("ptr:m:")) m.kind = parsePair(s, m) ? Kind::Move : Kind::None;
  else if (s.take("ptr:sc:")) m.kind = parsePair(s, m) ? Kind::Scroll : Kind::None;
  else if (s.starts("ptr:")) m.kind = Kind::Unsupported;
  else if (s.take("kbd:")) m.kind = parseKeyboard(s, m);
  return m;
}

// Adds a queued move or scroll to the one before it, so motion that waited
// behind a key press is one report. False if they don't belong together.
inline bool mergeMotion(Message &m, const Message &next) {
  if (m.kind != next.kind || (m.kind != Kind::Move && m.kind != Kind::Scroll)) return false;
  const float x = m.dx + next.dx, y = m.dy + next.dy;
  const float limit = 1500;  // 125 wheel notches on a Mac; one report holds 127
  if (x > limit || x < -limit || y > limit || y < -limit) return false;
  m.dx = x;
  m.dy = y;
  return true;
}

}  // namespace deck
