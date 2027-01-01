// Host tests for protocol.h and keymap.h: `just test-usb`.
#include <math.h>
#include <stdio.h>

#include <string>

#include "../keymap.h"

using namespace deck;

static int failures = 0;
#define CHECK(x) \
  do { if (!(x)) { printf("%s:%d: %s\n", __FILE__, __LINE__, #x); failures++; } } while (0)

static Message p(const std::string &s) {
  static std::string keep;  // Message::text points into the buffer
  keep = s;
  return parse(keep.data(), keep.size());
}
static bool near(float a, float b) { return fabsf(a - b) < 0.001f; }
static bool same(Stroke s, int mods, int key) { return s.mods == mods && s.key == key; }
static std::string typed(const std::string &s) {
  std::string out;
  TextReader r(s.data(), s.size());
  for (char c; r.next(c);) out += c;
  return out;
}
static std::string keys(const std::string &wire, Host host) {
  Message m = p(wire);
  if (m.kind != Kind::Key) return "none";
  Stroke s[2];
  std::string out;
  int n = keyStrokes(m.key, m.mods, host, s);
  for (int i = 0; i < n; i++) {
    char b[16];
    snprintf(b, sizeof b, "%s%X:%02X", i ? " " : "", s[i].mods, s[i].key);
    out += b;
  }
  return out;
}

int main() {
  // Commands
  CHECK(p("next").kind == Kind::Next && p("previous").kind == Kind::Previous);
  CHECK(p("start").kind == Kind::Start && p("end").kind == Kind::End && p("black").kind == Kind::Black);
  CHECK(p("keepalive").kind == Kind::Keepalive);
  CHECK(p("hello:Phone").kind == Kind::Hello);
  for (const char *bad : {"", "nex", "nextt", "hello:", "kbd:", "kbd:e:", "kbd:e:1", "kbd:e:-1:a", "kbd:e::a",
                          "kbd:k:nope", "kbd:k:cmd+", "kbd:c:", "kbd:c:ab", "kbd:c:é", "ptr:m:", "ptr:m:1",
                          "ptr:m:1,", "ptr:m:1,2,3", "ptr:m:1.,2", "ptr:m:nan,1", "ptr:m:1;2", "keepalive_ack"})
    CHECK(p(bad).kind == Kind::None);

  // Pointer
  Message m = p("ptr:m:3.5,-1.0");
  CHECK(m.kind == Kind::Move && near(m.dx, 3.5f) && near(m.dy, -1));
  m = p("ptr:sc:-12,0.25");
  CHECK(m.kind == Kind::Scroll && near(m.dx, -12) && near(m.dy, 0.25f));
  CHECK(near(p("ptr:m:99999999999999999999999999999999999999999999,0").dx, 30000));
  CHECK(p("ptr:click").kind == Kind::Click);
  CHECK(p("ptr:rclick").kind == Kind::RightClick);
  CHECK(p("ptr:down").kind == Kind::Press && p("ptr:hold").kind == Kind::Hold && p("ptr:up").kind == Kind::Release);
  for (const char *s : {"ptr:spot:1", "ptr:snap:1", "ptr:pull:strong", "kbd:s:1", "kbd:s:0"})
    CHECK(p(s).kind == Kind::Unsupported);

  // Edits
  m = p("kbd:e:3:a:b");
  CHECK(m.kind == Kind::Edit && m.deletes == 3 && std::string(m.text, m.textLen) == "a:b");
  CHECK(p("kbd:e:0:").kind == Kind::Edit);
  CHECK(p("kbd:e:500:").deletes == 500 && p("kbd:e:501:").deletes == 500);
  CHECK(p("kbd:e:99999999999999999999:").deletes == 500);
  CHECK(typed("Hi\r\nyou\n\t.") == "Hi\nyou\n\t.");
  CHECK(typed("“it’s” – ok") == "\"it's\" - ok");
  CHECK(typed("한글") == "??");
  CHECK(typed("a👨‍👩‍👧b👍🏽🇰🇷❤️") == "a?b???");
  CHECK(typed("e\xCC\x81") == "e");
  CHECK(typed("\xED\x95") == "?");  // Cut short: still one placeholder, no overrun

  // Every printable character has a key, and none share one
  bool used[2][256] = {};
  for (char c = ' '; c <= '~'; c++) {
    Stroke s = asciiStroke(c);
    CHECK(s.key && !used[s.mods ? 1 : 0][s.key]);
    used[s.mods ? 1 : 0][s.key] = true;
  }
  CHECK(same(asciiStroke('\\'), 0, 0x31) && same(asciiStroke(';'), 0, 0x33) && same(asciiStroke('/'), 0, 0x38));
  CHECK(same(asciiStroke('?'), kShift, 0x38) && same(asciiStroke(')'), kShift, 0x27) && same(asciiStroke('0'), 0, 0x27));
  CHECK(asciiStroke('\x01').key == 0);

  // Slides
  CHECK(same(slideStroke(Kind::Next, Host::Pc), 0, 0x4F) && same(slideStroke(Kind::Previous, Host::Pc), 0, 0x50));
  CHECK(same(slideStroke(Kind::Start, Host::Apple), 0, 0x28) && same(slideStroke(Kind::Start, Host::Pc), 0, 0x3E));

  // Named keys
  CHECK(keys("kbd:k:return", Host::Apple) == "0:28" && keys("kbd:k:fwddelete", Host::Pc) == "0:4C");
  CHECK(keys("kbd:k:shift+cmd+left", Host::Apple) == "A:50" && keys("kbd:k:cmd+shift+left", Host::Pc) == "2:4A");
  CHECK(keys("kbd:k:opt+left", Host::Apple) == "4:50" && keys("kbd:k:opt+left", Host::Pc) == "1:50");
  CHECK(keys("kbd:k:cmd+delete", Host::Apple) == "8:2A" && keys("kbd:k:cmd+delete", Host::Pc) == "2:4A 0:2A");
  CHECK(keys("kbd:k:cmd+up", Host::Pc) == "1:4A" && keys("kbd:k:opt+tab", Host::Pc) == "4:2B");

  // Shortcuts
  m = p("kbd:c:c");
  CHECK(m.mods.cmd && same(shortcutStroke(m.ch, m.mods, Host::Apple), kGui, 0x06));
  CHECK(same(shortcutStroke(m.ch, m.mods, Host::Pc), kCtrl, 0x06));
  m = p("kbd:c:shift+cmd+Z");
  CHECK(same(shortcutStroke(m.ch, m.mods, Host::Apple), kGui | kShift, 0x1D));
  m = p("kbd:c:ctrl+c");
  CHECK(!m.mods.cmd && same(shortcutStroke(m.ch, m.mods, Host::Apple), kCtrl, 0x06));
  m = p("kbd:c:cmd++");
  CHECK(m.ch == '+' && same(shortcutStroke(m.ch, m.mods, Host::Apple), kGui | kShift, 0x2E));

  m = p("kbd:c: ");
  CHECK(m.kind == Kind::Shortcut && same(shortcutStroke(m.ch, m.mods, Host::Apple), kGui, 0x2C));
  // Every modifier combination reaches every printable key
  const char *const marks[] = {"ctrl+", "opt+", "shift+", "cmd+"};
  const uint8_t bits[] = {kCtrl, kAlt, kShift, kGui};
  for (int set = 1; set < 16; set++) {
    std::string prefix = "kbd:c:";
    int want = 0;
    for (int i = 0; i < 4; i++) if (set & (1 << i)) { prefix += marks[i]; want |= bits[i]; }
    for (char c = ' '; c <= '~'; c++) {
      m = p(prefix + c);
      const bool capital = c >= 'A' && c <= 'Z';
      const Stroke plain = asciiStroke(c);
      CHECK(m.kind == Kind::Shortcut && m.ch == c);
      CHECK(same(shortcutStroke(m.ch, m.mods, Host::Apple), want | (capital ? 0 : plain.mods), plain.key));
    }
  }

  // Motion keeps its fractions
  Accumulator a = {0, 0};
  int16_t x, y, total = 0;
  for (int i = 0; i < 100; i++) { a.add(0.25f, -0.25f, x, y); total += x; }
  CHECK(total == 25);
  Message moved = p("ptr:m:1.5,-2");
  CHECK(mergeMotion(moved, p("ptr:m:2,1")) && near(moved.dx, 3.5) && near(moved.dy, -1));
  CHECK(!mergeMotion(moved, p("ptr:sc:1,1")) && !mergeMotion(moved, p("ptr:click")));
  CHECK(!mergeMotion(moved, p("ptr:m:3000,0")) && near(moved.dx, 3.5));
  Message key = p("next");
  CHECK(!mergeMotion(key, p("next")));

  float wheel, pan;
  scrollNotches(60, 60, Host::Pc, wheel, pan);
  CHECK(near(wheel, 1) && near(pan, -1));
  scrollNotches(12, 12, Host::Apple, wheel, pan);
  CHECK(near(wheel, -1) && near(pan, 1));

  printf(failures ? "%d failed\n" : "all passed\n", failures);
  return failures != 0;
}
