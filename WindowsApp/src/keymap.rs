//! Remote keys → Windows virtual keys, and how typed text is turned into
//! input events. Platform independent (virtual-key codes are plain numbers)
//! so the translation tables are unit tested on any host.

use crate::protocol::{Key, Modifiers, SlideCommand};

/// Windows virtual-key codes used here (`winuser.h`).
pub mod vk {
    pub const BACK: u16 = 0x08;
    pub const TAB: u16 = 0x09;
    pub const RETURN: u16 = 0x0D;
    pub const SHIFT: u16 = 0x10;
    pub const CONTROL: u16 = 0x11;
    pub const MENU: u16 = 0x12; // Alt
    pub const ESCAPE: u16 = 0x1B;
    pub const PRIOR: u16 = 0x21; // Page Up
    pub const NEXT: u16 = 0x22; // Page Down
    pub const END: u16 = 0x23;
    pub const HOME: u16 = 0x24;
    pub const LEFT: u16 = 0x25;
    pub const UP: u16 = 0x26;
    pub const RIGHT: u16 = 0x27;
    pub const DOWN: u16 = 0x28;
    pub const INSERT: u16 = 0x2D;
    pub const DELETE: u16 = 0x2E;
    pub const KEY_B: u16 = 0x42;
    pub const F5: u16 = 0x74;
}

/// Windows modifier keys held around one key press.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct WinMods {
    pub ctrl: bool,
    pub alt: bool,
    pub shift: bool,
}

impl WinMods {
    pub const NONE: WinMods = WinMods { ctrl: false, alt: false, shift: false };

    /// The generic mapping: `cmd` → Ctrl, `ctrl` → Ctrl, `opt` → Alt, `shift` → Shift.
    pub fn from_remote(m: Modifiers) -> WinMods {
        WinMods { ctrl: m.cmd || m.ctrl, alt: m.opt, shift: m.shift }
    }

    /// The virtual keys to hold, in press order.
    pub fn keys(self) -> Vec<u16> {
        let mut out = Vec::with_capacity(3);
        if self.ctrl {
            out.push(vk::CONTROL);
        }
        if self.alt {
            out.push(vk::MENU);
        }
        if self.shift {
            out.push(vk::SHIFT);
        }
        out
    }
}

/// One key press (down, short hold, up) with modifiers held around it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Stroke {
    pub vk: u16,
    pub mods: WinMods,
}

impl Stroke {
    pub const fn plain(vk: u16) -> Stroke {
        Stroke { vk, mods: WinMods::NONE }
    }
}

/// Slide command → key. `start` is F5: PowerPoint starts a slideshow with
/// F5, and Return does nothing outside one.
pub fn slide_vk(cmd: SlideCommand) -> u16 {
    match cmd {
        SlideCommand::Next => vk::RIGHT,
        SlideCommand::Previous => vk::LEFT,
        SlideCommand::Start => vk::F5,
        SlideCommand::End => vk::ESCAPE,
        SlideCommand::Black => vk::KEY_B,
    }
}

pub fn key_vk(key: Key) -> u16 {
    match key {
        Key::Return => vk::RETURN,
        Key::Tab => vk::TAB,
        Key::Escape => vk::ESCAPE,
        Key::Delete => vk::BACK,
        Key::Left => vk::LEFT,
        Key::Right => vk::RIGHT,
        Key::Up => vk::UP,
        Key::Down => vk::DOWN,
        Key::ForwardDelete => vk::DELETE,
        Key::Home => vk::HOME,
        Key::End => vk::END,
        Key::PageUp => vk::PRIOR,
        Key::PageDown => vk::NEXT,
    }
}

/// Keys that need `KEYEVENTF_EXTENDEDKEY`. Without it Windows reads the
/// navigation cluster as the numeric keypad: with Num Lock on, Shift+← then
/// releases Shift and types a 4.
pub fn is_extended(vk_code: u16) -> bool {
    matches!(
        vk_code,
        vk::PRIOR | vk::NEXT | vk::END | vk::HOME | vk::LEFT | vk::UP | vk::RIGHT | vk::DOWN | vk::INSERT | vk::DELETE
    )
}

/// `kbd:k:` → the strokes that do the same thing on Windows.
///
/// ⌘ shortcuts that mean something else on Windows are translated
/// (Protocol.md, "Modifier mapping on Windows"); Shift is kept so the
/// selecting variants work (⇧⌘← → Shift+Home). Everything else uses the
/// generic modifier mapping.
pub fn translate_key(key: Key, m: Modifiers) -> Vec<Stroke> {
    // Modifiers that carry over into a translated stroke.
    let keep = WinMods { ctrl: m.ctrl, alt: false, shift: m.shift };
    let with_ctrl = WinMods { ctrl: true, ..keep };

    if m.cmd {
        match key {
            Key::Left => return vec![Stroke { vk: vk::HOME, mods: keep }],
            Key::Right => return vec![Stroke { vk: vk::END, mods: keep }],
            Key::Up => return vec![Stroke { vk: vk::HOME, mods: with_ctrl }],
            Key::Down => return vec![Stroke { vk: vk::END, mods: with_ctrl }],
            // Delete to the start of the line.
            Key::Delete => {
                return vec![
                    Stroke { vk: vk::HOME, mods: WinMods { shift: true, ..WinMods::NONE } },
                    Stroke::plain(vk::BACK),
                ]
            }
            // Not in the spec table: ⌘⌦ (delete to end of line), by symmetry.
            Key::ForwardDelete => {
                return vec![
                    Stroke { vk: vk::END, mods: WinMods { shift: true, ..WinMods::NONE } },
                    Stroke::plain(vk::DELETE),
                ]
            }
            _ => {}
        }
    }
    if m.opt {
        match key {
            Key::Left => return vec![Stroke { vk: vk::LEFT, mods: with_ctrl }],
            Key::Right => return vec![Stroke { vk: vk::RIGHT, mods: with_ctrl }],
            Key::Delete => return vec![Stroke { vk: vk::BACK, mods: with_ctrl }],
            // Not in the spec table: ⌥↑/↓ (paragraph) and ⌥⌦ (word forward).
            // Alt+↑ would be "move line up" in many editors, or "parent folder".
            Key::Up => return vec![Stroke { vk: vk::UP, mods: with_ctrl }],
            Key::Down => return vec![Stroke { vk: vk::DOWN, mods: with_ctrl }],
            Key::ForwardDelete => return vec![Stroke { vk: vk::DELETE, mods: with_ctrl }],
            _ => {}
        }
    }
    vec![Stroke { vk: key_vk(key), mods: WinMods::from_remote(m) }]
}

/// The virtual key for a shortcut character when the keyboard layout can't
/// say (no layout key produces it): letters and digits map to their ASCII
/// virtual keys, which is what every Latin layout uses for them.
pub fn fallback_char_vk(ch: char) -> Option<u16> {
    let upper = ch.to_ascii_uppercase();
    (upper.is_ascii_uppercase() || upper.is_ascii_digit()).then_some(upper as u16)
}

/// One step of typing a `kbd:e:` insert.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TypePiece {
    /// Press a key (Return for line breaks, Tab for tabs).
    Key(u16),
    /// UTF-16 units to send as `KEYEVENTF_UNICODE` events, at most
    /// [`UNICODE_CHUNK`] long and never splitting a surrogate pair.
    Units(Vec<u16>),
}

/// UTF-16 units sent in one `SendInput` batch.
pub const UNICODE_CHUNK: usize = 20;

/// Splits text into keys and Unicode chunks. A line break (`\n`, `\r`,
/// `\r\n`, and the other Unicode line separators) is one Return; a tab is
/// one Tab key.
pub fn plan_text(text: &str) -> Vec<TypePiece> {
    let mut out = Vec::new();
    let mut units: Vec<u16> = Vec::new();
    let mut chars = text.chars().peekable();

    fn flush(out: &mut Vec<TypePiece>, units: &mut Vec<u16>) {
        if !units.is_empty() {
            out.push(TypePiece::Units(std::mem::take(units)));
        }
    }

    while let Some(c) = chars.next() {
        match c {
            '\r' => {
                if chars.peek() == Some(&'\n') {
                    chars.next();
                }
                flush(&mut out, &mut units);
                out.push(TypePiece::Key(vk::RETURN));
            }
            '\n' | '\u{0B}' | '\u{0C}' | '\u{85}' | '\u{2028}' | '\u{2029}' => {
                flush(&mut out, &mut units);
                out.push(TypePiece::Key(vk::RETURN));
            }
            '\t' => {
                flush(&mut out, &mut units);
                out.push(TypePiece::Key(vk::TAB));
            }
            _ => {
                let mut buf = [0u16; 2];
                let encoded = c.encode_utf16(&mut buf);
                if units.len() + encoded.len() > UNICODE_CHUNK {
                    flush(&mut out, &mut units);
                }
                units.extend_from_slice(encoded);
            }
        }
    }
    flush(&mut out, &mut units);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const fn mods(ctrl: bool, opt: bool, shift: bool, cmd: bool) -> Modifiers {
        Modifiers { ctrl, opt, shift, cmd }
    }
    const CMD: Modifiers = mods(false, false, false, true);
    const OPT: Modifiers = mods(false, true, false, false);
    const SHIFT_CMD: Modifiers = mods(false, false, true, true);
    const CTRL: WinMods = WinMods { ctrl: true, alt: false, shift: false };
    const SHIFT: WinMods = WinMods { ctrl: false, alt: false, shift: true };

    #[test]
    fn slides() {
        assert_eq!(slide_vk(SlideCommand::Next), vk::RIGHT);
        assert_eq!(slide_vk(SlideCommand::Previous), vk::LEFT);
        assert_eq!(slide_vk(SlideCommand::Start), vk::F5);
        assert_eq!(slide_vk(SlideCommand::End), vk::ESCAPE);
        assert_eq!(slide_vk(SlideCommand::Black), 0x42);
    }

    #[test]
    fn plain_keys() {
        let table = [
            (Key::Return, vk::RETURN),
            (Key::Tab, vk::TAB),
            (Key::Escape, vk::ESCAPE),
            (Key::Delete, vk::BACK),
            (Key::Left, vk::LEFT),
            (Key::Right, vk::RIGHT),
            (Key::Up, vk::UP),
            (Key::Down, vk::DOWN),
            (Key::ForwardDelete, vk::DELETE),
            (Key::Home, vk::HOME),
            (Key::End, vk::END),
            (Key::PageUp, vk::PRIOR),
            (Key::PageDown, vk::NEXT),
        ];
        for (key, code) in table {
            assert_eq!(translate_key(key, Modifiers::NONE), vec![Stroke::plain(code)], "{key:?}");
        }
    }

    #[test]
    fn generic_modifiers() {
        assert_eq!(translate_key(Key::Tab, mods(false, false, true, false)), vec![Stroke { vk: vk::TAB, mods: SHIFT }]);
        assert_eq!(translate_key(Key::Return, CMD), vec![Stroke { vk: vk::RETURN, mods: CTRL }]);
        assert_eq!(
            translate_key(Key::Tab, mods(true, true, true, false)),
            vec![Stroke { vk: vk::TAB, mods: WinMods { ctrl: true, alt: true, shift: true } }]
        );
        assert_eq!(
            translate_key(Key::Escape, OPT),
            vec![Stroke { vk: vk::ESCAPE, mods: WinMods { alt: true, ..WinMods::NONE } }]
        );
    }

    #[test]
    fn mac_shortcut_translations() {
        assert_eq!(translate_key(Key::Left, CMD), vec![Stroke::plain(vk::HOME)]);
        assert_eq!(translate_key(Key::Right, CMD), vec![Stroke::plain(vk::END)]);
        assert_eq!(translate_key(Key::Up, CMD), vec![Stroke { vk: vk::HOME, mods: CTRL }]);
        assert_eq!(translate_key(Key::Down, CMD), vec![Stroke { vk: vk::END, mods: CTRL }]);
        assert_eq!(translate_key(Key::Left, OPT), vec![Stroke { vk: vk::LEFT, mods: CTRL }]);
        assert_eq!(translate_key(Key::Right, OPT), vec![Stroke { vk: vk::RIGHT, mods: CTRL }]);
        assert_eq!(
            translate_key(Key::Delete, CMD),
            vec![Stroke { vk: vk::HOME, mods: SHIFT }, Stroke::plain(vk::BACK)]
        );
        assert_eq!(translate_key(Key::Delete, OPT), vec![Stroke { vk: vk::BACK, mods: CTRL }]);
    }

    #[test]
    fn selection_keeps_shift() {
        assert_eq!(translate_key(Key::Left, SHIFT_CMD), vec![Stroke { vk: vk::HOME, mods: SHIFT }]);
        assert_eq!(
            translate_key(Key::Down, SHIFT_CMD),
            vec![Stroke { vk: vk::END, mods: WinMods { ctrl: true, alt: false, shift: true } }]
        );
        assert_eq!(
            translate_key(Key::Right, mods(false, true, true, false)),
            vec![Stroke { vk: vk::RIGHT, mods: WinMods { ctrl: true, alt: false, shift: true } }]
        );
    }

    #[test]
    fn extended_keys() {
        for code in [vk::LEFT, vk::RIGHT, vk::UP, vk::DOWN, vk::HOME, vk::END, vk::PRIOR, vk::NEXT, vk::DELETE] {
            assert!(is_extended(code));
        }
        for code in [vk::RETURN, vk::TAB, vk::BACK, vk::ESCAPE, vk::F5, vk::KEY_B] {
            assert!(!is_extended(code));
        }
    }

    #[test]
    fn modifier_press_order() {
        assert_eq!(WinMods { ctrl: true, alt: true, shift: true }.keys(), vec![vk::CONTROL, vk::MENU, vk::SHIFT]);
        assert!(WinMods::NONE.keys().is_empty());
    }

    #[test]
    fn fallback_vk() {
        assert_eq!(fallback_char_vk('a'), Some(0x41));
        assert_eq!(fallback_char_vk('Z'), Some(0x5A));
        assert_eq!(fallback_char_vk('7'), Some(0x37));
        assert_eq!(fallback_char_vk('/'), None);
        assert_eq!(fallback_char_vk('ж'), None);
    }

    #[test]
    fn plan_plain_text() {
        assert_eq!(plan_text("hi"), vec![TypePiece::Units(vec![0x68, 0x69])]);
        assert_eq!(plan_text(""), vec![]);
    }

    #[test]
    fn plan_newlines_and_tabs_are_keys() {
        assert_eq!(
            plan_text("a\nb\r\nc\td\re"),
            vec![
                TypePiece::Units(vec!['a' as u16]),
                TypePiece::Key(vk::RETURN),
                TypePiece::Units(vec!['b' as u16]),
                TypePiece::Key(vk::RETURN),
                TypePiece::Units(vec!['c' as u16]),
                TypePiece::Key(vk::TAB),
                TypePiece::Units(vec!['d' as u16]),
                TypePiece::Key(vk::RETURN),
                TypePiece::Units(vec!['e' as u16]),
            ]
        );
        assert_eq!(plan_text("\n\n"), vec![TypePiece::Key(vk::RETURN), TypePiece::Key(vk::RETURN)]);
    }

    #[test]
    fn plan_keeps_surrogate_pairs_together() {
        // 19 ASCII units, then an emoji (2 units) must start a new chunk.
        let text = format!("{}🎉", "x".repeat(19));
        let plan = plan_text(&text);
        assert_eq!(plan.len(), 2);
        assert_eq!(plan[1], TypePiece::Units(vec![0xD83C, 0xDF89]));
        for piece in plan_text(&"😀".repeat(50)) {
            let TypePiece::Units(u) = piece else { panic!() };
            assert!(u.len() <= UNICODE_CHUNK && u.len() % 2 == 0);
        }
    }

    #[test]
    fn plan_round_trips_text() {
        let text = "Hello, 세계! 👋🏽 ünïcödé";
        let units: Vec<u16> = plan_text(text)
            .into_iter()
            .flat_map(|p| match p {
                TypePiece::Units(u) => u,
                TypePiece::Key(_) => panic!(),
            })
            .collect();
        assert_eq!(String::from_utf16(&units).unwrap(), text);
    }
}
