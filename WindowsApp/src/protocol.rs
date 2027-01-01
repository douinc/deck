//! The Deck wire protocol (see `wiki/Protocol.md`), parsed into Rust types.
//!
//! Platform independent so `cargo test` runs anywhere. Mirrors
//! `Shared/RemoteCommand.swift`: `RemoteCommand`, `PointerMessage` and
//! `KeyboardMessage`. Anything unrecognised parses to `None` and is ignored,
//! which is how old receivers stay compatible with new remotes.

/// Bluetooth LE identifiers (`Shared/BluetoothConfig.swift`).
pub mod uuids {
    /// The Deck primary service, advertised.
    pub const SERVICE: u128 = 0x5B855ADD_EC3F_4473_B0C1_1F0FB7C6777A;
    /// Remote → receiver. Write and write without response.
    pub const COMMAND: u128 = 0x232B5B42_120F_4649_AF36_3137E01105B2;
    /// Receiver → remote. Notify (`keepalive_ack` or `ptr:snapped`).
    pub const ACK: u128 = 0x5AF8FB1C_DD88_4886_8C51_5A2805DCB3F3;
    /// Read only. The receiver's full display name.
    pub const NAME: u128 = 0xFB618688_1A02_413C_84E1_696CAA06FC69;
}

/// First write after connecting: `hello:<remote's device name>`.
pub const HELLO_PREFIX: &str = "hello:";
/// Receiver → remote reply to a keepalive.
pub const KEEPALIVE_ACK: &str = "keepalive_ack";
/// Optional receiver notification sent only to the originating remote.
pub const POINTER_SNAPPED: &str = "ptr:snapped";
/// Answers every `ptr:up`: tells the remote this receiver can drag.
pub const POINTER_CAN_DRAG: &str = "ptr:candrag";
/// A remote unheard from for this long is dropped from the connected list.
pub const STALE_TIMEOUT_SECS: u64 = 15;
/// Cap on `kbd:e:` backspaces, so one message can't wipe a document.
pub const MAX_DELETE: usize = 500;

/// One wire string, decoded.
#[derive(Debug, Clone, PartialEq)]
pub enum Message {
    Slide(SlideCommand),
    /// Link probe; answered with a `keepalive_ack` notification.
    Keepalive,
    /// Receiver → remote only. Ignored if a remote sends it.
    KeepaliveAck,
    /// `hello:<name>`. Never empty.
    Hello(String),
    Pointer(PointerMessage),
    Keyboard(KeyboardMessage),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SlideCommand {
    Next,
    Previous,
    Start,
    End,
    Black,
}

impl SlideCommand {
    #[cfg(test)]
    pub fn wire(self) -> &'static str {
        match self {
            SlideCommand::Next => "next",
            SlideCommand::Previous => "previous",
            SlideCommand::Start => "start",
            SlideCommand::End => "end",
            SlideCommand::Black => "black",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum PointerMessage {
    /// Relative motion in points, y down.
    Move { dx: f64, dy: f64 },
    /// Left click at the cursor.
    Click,
    /// Right click at the cursor.
    RightClick,
    /// Primary button down, for a drag.
    Press,
    /// Still down; re-sent every 0.5 s while dragging.
    Hold,
    /// Primary button up. Harmless when it isn't down.
    Release,
    /// Move the content under the cursor by (dx, dy) points, y down (natural).
    Scroll { dx: f64, dy: f64 },
    /// Spotlight on/off; "on" is re-sent every 0.5 s while held.
    Spotlight(bool),
    /// Enable or disable magnetic attraction for this hold.
    Snap(bool),
    /// How hard the attraction pulls; sent just before `Snap(true)`.
    SnapStrength(SnapStrength),
}

/// `ptr:pull:<light|medium|strong>`. Mirrors `SnapStrength` in Swift.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum SnapStrength {
    Light,
    #[default]
    Medium,
    Strong,
}

impl SnapStrength {
    /// Multiplies the pull radius and hold area. Medium is the 2.3 tuning.
    pub fn reach(self) -> f64 {
        match self {
            SnapStrength::Light => 0.6,
            SnapStrength::Medium => 1.0,
            SnapStrength::Strong => 1.6,
        }
    }
}

/// Accessor for one modifier flag, paired with its wire mark.
type ModifierField = fn(&mut Modifiers) -> &mut bool;

/// Modifier marks on `kbd:k:` and `kbd:c:` (Mac names, as on the wire).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Hash)]
pub struct Modifiers {
    pub ctrl: bool,
    pub opt: bool,
    pub shift: bool,
    pub cmd: bool,
}

impl Modifiers {
    pub const NONE: Modifiers = Modifiers { ctrl: false, opt: false, shift: false, cmd: false };
    pub const CMD: Modifiers = Modifiers { ctrl: false, opt: false, shift: false, cmd: true };

    pub fn is_empty(self) -> bool {
        self == Self::NONE
    }

    /// Wire marks, in the order they are written.
    const MARKS: [(&'static str, ModifierField); 4] =
        [("ctrl+", |m| &mut m.ctrl), ("opt+", |m| &mut m.opt), ("shift+", |m| &mut m.shift), ("cmd+", |m| &mut m.cmd)];

    /// Reads marks off the front of `text`, in any order, always leaving at
    /// least one character (the key name, or the shortcut's character).
    pub fn parse(text: &str) -> (Modifiers, &str) {
        let mut mods = Modifiers::NONE;
        let mut rest = text;
        let mut found = true;
        while found {
            found = false;
            for (mark, field) in Self::MARKS {
                let slot = field(&mut mods);
                if !*slot && rest.starts_with(mark) && rest.chars().count() > mark.len() {
                    *slot = true;
                    rest = &rest[mark.len()..];
                    found = true;
                }
            }
        }
        (mods, rest)
    }

    /// The marks as written on the wire (`ctrl+opt+shift+cmd+` order).
    #[cfg(test)]
    pub fn wire_prefix(self) -> String {
        let mut out = String::new();
        let mut copy = self;
        for (mark, field) in Self::MARKS {
            if *field(&mut copy) {
                out.push_str(mark);
            }
        }
        out
    }
}

/// Named keys on `kbd:k:`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Key {
    Return,
    Tab,
    Escape,
    /// Backspace.
    Delete,
    Left,
    Right,
    Up,
    Down,
    ForwardDelete,
    Home,
    End,
    PageUp,
    PageDown,
}

impl Key {
    pub const ALL: [Key; 13] = [
        Key::Return,
        Key::Tab,
        Key::Escape,
        Key::Delete,
        Key::Left,
        Key::Right,
        Key::Up,
        Key::Down,
        Key::ForwardDelete,
        Key::Home,
        Key::End,
        Key::PageUp,
        Key::PageDown,
    ];

    pub fn wire(self) -> &'static str {
        match self {
            Key::Return => "return",
            Key::Tab => "tab",
            Key::Escape => "escape",
            Key::Delete => "delete",
            Key::Left => "left",
            Key::Right => "right",
            Key::Up => "up",
            Key::Down => "down",
            Key::ForwardDelete => "fwddelete",
            Key::Home => "home",
            Key::End => "end",
            Key::PageUp => "pageup",
            Key::PageDown => "pagedown",
        }
    }

    pub fn from_wire(name: &str) -> Option<Key> {
        Key::ALL.into_iter().find(|k| k.wire() == name)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum KeyboardMessage {
    /// The remote's keyboard opened (`true`) or closed.
    Session(bool),
    /// Backspace `delete` times (uncapped here; the receiver caps it), then
    /// type `insert`.
    Edit { delete: usize, insert: String },
    /// One key press with modifiers.
    Key { key: Key, mods: Modifiers },
    /// Modifiers + one character. A bare character on the wire means ⌘.
    Shortcut { ch: char, mods: Modifiers },
}

/// Decodes one wire string. `None` for anything unrecognised.
pub fn parse(wire: &str) -> Option<Message> {
    match wire {
        "next" => return Some(Message::Slide(SlideCommand::Next)),
        "previous" => return Some(Message::Slide(SlideCommand::Previous)),
        "start" => return Some(Message::Slide(SlideCommand::Start)),
        "end" => return Some(Message::Slide(SlideCommand::End)),
        "black" => return Some(Message::Slide(SlideCommand::Black)),
        "keepalive" => return Some(Message::Keepalive),
        KEEPALIVE_ACK => return Some(Message::KeepaliveAck),
        _ => {}
    }
    if let Some(name) = wire.strip_prefix(HELLO_PREFIX) {
        return (!name.is_empty()).then(|| Message::Hello(name.to_string()));
    }
    if let Some(body) = wire.strip_prefix("ptr:") {
        return parse_pointer(body).map(Message::Pointer);
    }
    if let Some(body) = wire.strip_prefix("kbd:") {
        return parse_keyboard(body).map(Message::Keyboard);
    }
    None
}

fn parse_pointer(body: &str) -> Option<PointerMessage> {
    match body {
        "click" => return Some(PointerMessage::Click),
        "rclick" => return Some(PointerMessage::RightClick),
        "down" => return Some(PointerMessage::Press),
        "hold" => return Some(PointerMessage::Hold),
        "up" => return Some(PointerMessage::Release),
        "spot:1" => return Some(PointerMessage::Spotlight(true)),
        "spot:0" => return Some(PointerMessage::Spotlight(false)),
        "snap:1" => return Some(PointerMessage::Snap(true)),
        "snap:0" => return Some(PointerMessage::Snap(false)),
        "pull:light" => return Some(PointerMessage::SnapStrength(SnapStrength::Light)),
        "pull:medium" => return Some(PointerMessage::SnapStrength(SnapStrength::Medium)),
        "pull:strong" => return Some(PointerMessage::SnapStrength(SnapStrength::Strong)),
        _ => {}
    }
    let (is_scroll, pair) = match body.strip_prefix("sc:") {
        Some(rest) => (true, rest),
        None => (false, body.strip_prefix("m:")?),
    };
    let (dx, dy) = parse_pair(pair)?;
    Some(if is_scroll { PointerMessage::Scroll { dx, dy } } else { PointerMessage::Move { dx, dy } })
}

/// `<dx>,<dy>` with `.` as the decimal separator. Whole numbers are fine.
fn parse_pair(text: &str) -> Option<(f64, f64)> {
    let mut parts = text.split(',');
    let dx = parse_number(parts.next()?)?;
    let dy = parse_number(parts.next()?)?;
    if parts.next().is_some() {
        return None;
    }
    Some((dx, dy))
}

fn parse_number(text: &str) -> Option<f64> {
    // Rust's parser is locale independent; reject inf/NaN, which no remote sends.
    text.parse::<f64>().ok().filter(|v| v.is_finite())
}

fn parse_keyboard(body: &str) -> Option<KeyboardMessage> {
    let mut chars = body.chars();
    let kind = chars.next()?;
    if chars.next()? != ':' {
        return None;
    }
    let payload = &body[kind.len_utf8() + 1..];
    match kind {
        's' => match payload {
            "1" => Some(KeyboardMessage::Session(true)),
            "0" => Some(KeyboardMessage::Session(false)),
            _ => None,
        },
        'e' => {
            // The text may itself contain colons: split on the first one only.
            let (count, text) = payload.split_once(':')?;
            let delete = count.parse::<i64>().ok().filter(|n| *n >= 0)?;
            Some(KeyboardMessage::Edit { delete: delete as usize, insert: text.to_string() })
        }
        'k' => {
            let (mods, name) = Modifiers::parse(payload);
            Some(KeyboardMessage::Key { key: Key::from_wire(name)?, mods })
        }
        'c' => {
            let (mods, rest) = Modifiers::parse(payload);
            let mut it = rest.chars();
            let ch = it.next()?;
            if it.next().is_some() {
                return None;
            }
            let mods = if mods.is_empty() { Modifiers::CMD } else { mods };
            Some(KeyboardMessage::Shortcut { ch, mods })
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn kbd(wire: &str) -> Option<KeyboardMessage> {
        match parse(wire)? {
            Message::Keyboard(k) => Some(k),
            _ => None,
        }
    }

    fn ptr(wire: &str) -> Option<PointerMessage> {
        match parse(wire)? {
            Message::Pointer(p) => Some(p),
            _ => None,
        }
    }

    #[test]
    fn slide_commands() {
        assert_eq!(parse("next"), Some(Message::Slide(SlideCommand::Next)));
        assert_eq!(parse("previous"), Some(Message::Slide(SlideCommand::Previous)));
        assert_eq!(parse("start"), Some(Message::Slide(SlideCommand::Start)));
        assert_eq!(parse("end"), Some(Message::Slide(SlideCommand::End)));
        assert_eq!(parse("black"), Some(Message::Slide(SlideCommand::Black)));
        assert_eq!(parse("keepalive"), Some(Message::Keepalive));
        assert_eq!(parse("keepalive_ack"), Some(Message::KeepaliveAck));
        for c in
            [SlideCommand::Next, SlideCommand::Previous, SlideCommand::Start, SlideCommand::End, SlideCommand::Black]
        {
            assert_eq!(parse(c.wire()), Some(Message::Slide(c)));
        }
    }

    #[test]
    fn unknown_is_ignored() {
        for wire in [
            "",
            "Next",
            "next ",
            "laser",
            "ptr:",
            "ptr:zoom:1",
            "kbd:",
            "kbd:x:1",
            "kbd:s",
            "kbd:s:2",
            "kbd:k:",
            "kbd:k:space",
            "hello",
            "spot:1",
        ] {
            assert_eq!(parse(wire), None, "{wire:?}");
        }
    }

    #[test]
    fn hello() {
        assert_eq!(parse("hello:Donny's iPhone"), Some(Message::Hello("Donny's iPhone".into())));
        assert_eq!(parse("hello:a:b"), Some(Message::Hello("a:b".into())));
        assert_eq!(parse("hello:"), None);
    }

    #[test]
    fn pointer() {
        assert_eq!(ptr("ptr:m:3.5,-1.0"), Some(PointerMessage::Move { dx: 3.5, dy: -1.0 }));
        assert_eq!(ptr("ptr:m:12,-7"), Some(PointerMessage::Move { dx: 12.0, dy: -7.0 }));
        assert_eq!(ptr("ptr:sc:0.0,-4.2"), Some(PointerMessage::Scroll { dx: 0.0, dy: -4.2 }));
        assert_eq!(ptr("ptr:click"), Some(PointerMessage::Click));
        assert_eq!(ptr("ptr:rclick"), Some(PointerMessage::RightClick));
        assert_eq!(ptr("ptr:down"), Some(PointerMessage::Press));
        assert_eq!(ptr("ptr:hold"), Some(PointerMessage::Hold));
        assert_eq!(ptr("ptr:up"), Some(PointerMessage::Release));
        assert_eq!(ptr("ptr:spot:1"), Some(PointerMessage::Spotlight(true)));
        assert_eq!(ptr("ptr:spot:0"), Some(PointerMessage::Spotlight(false)));
        assert_eq!(ptr("ptr:snap:1"), Some(PointerMessage::Snap(true)));
        assert_eq!(ptr("ptr:snap:0"), Some(PointerMessage::Snap(false)));
        assert_eq!(ptr("ptr:pull:light"), Some(PointerMessage::SnapStrength(SnapStrength::Light)));
        assert_eq!(ptr("ptr:pull:medium"), Some(PointerMessage::SnapStrength(SnapStrength::Medium)));
        assert_eq!(ptr("ptr:pull:strong"), Some(PointerMessage::SnapStrength(SnapStrength::Strong)));
        for bad in [
            "ptr:m:1",
            "ptr:m:1,2,3",
            "ptr:m:1;2",
            "ptr:m:a,b",
            "ptr:m:1,5,",
            "ptr:m:inf,0",
            "ptr:m:NaN,0",
            "ptr:m:1,0;",
            "ptr:sc:",
            "ptr:spot:2",
            "ptr:pull:",
            "ptr:pull:max",
            "ptr:m:3,5;",
        ] {
            assert_eq!(ptr(bad), None, "{bad:?}");
        }
    }

    #[test]
    fn keyboard_session() {
        assert_eq!(kbd("kbd:s:1"), Some(KeyboardMessage::Session(true)));
        assert_eq!(kbd("kbd:s:0"), Some(KeyboardMessage::Session(false)));
    }

    #[test]
    fn keyboard_edit_splits_on_first_colon() {
        assert_eq!(kbd("kbd:e:0:hello"), Some(KeyboardMessage::Edit { delete: 0, insert: "hello".into() }));
        assert_eq!(kbd("kbd:e:3:a:b:c"), Some(KeyboardMessage::Edit { delete: 3, insert: "a:b:c".into() }));
        assert_eq!(kbd("kbd:e:2:"), Some(KeyboardMessage::Edit { delete: 2, insert: String::new() }));
        assert_eq!(kbd("kbd:e:0:한글 🎉\n"), Some(KeyboardMessage::Edit { delete: 0, insert: "한글 🎉\n".into() }));
        assert_eq!(kbd("kbd:e:9999:x"), Some(KeyboardMessage::Edit { delete: 9999, insert: "x".into() }));
        assert_eq!(kbd("kbd:e:-1:x"), None);
        assert_eq!(kbd("kbd:e:x:y"), None);
        assert_eq!(kbd("kbd:e:5"), None);
    }

    #[test]
    fn keyboard_keys_and_modifiers_any_order() {
        assert_eq!(kbd("kbd:k:return"), Some(KeyboardMessage::Key { key: Key::Return, mods: Modifiers::NONE }));
        let shift_cmd = Modifiers { shift: true, cmd: true, ..Modifiers::NONE };
        assert_eq!(kbd("kbd:k:shift+cmd+left"), Some(KeyboardMessage::Key { key: Key::Left, mods: shift_cmd }));
        assert_eq!(kbd("kbd:k:cmd+shift+left"), Some(KeyboardMessage::Key { key: Key::Left, mods: shift_cmd }));
        let all = Modifiers { ctrl: true, opt: true, shift: true, cmd: true };
        assert_eq!(
            kbd("kbd:k:cmd+opt+shift+ctrl+pagedown"),
            Some(KeyboardMessage::Key { key: Key::PageDown, mods: all })
        );
        for key in Key::ALL {
            assert_eq!(
                kbd(&format!("kbd:k:{}", key.wire())),
                Some(KeyboardMessage::Key { key, mods: Modifiers::NONE })
            );
        }
        assert_eq!(kbd("kbd:k:cmd+"), None);
        assert_eq!(kbd("kbd:k:cmd+cmd+left"), None);
    }

    #[test]
    fn keyboard_shortcuts() {
        assert_eq!(kbd("kbd:c:a"), Some(KeyboardMessage::Shortcut { ch: 'a', mods: Modifiers::CMD }));
        assert_eq!(kbd("kbd:c:cmd+a"), Some(KeyboardMessage::Shortcut { ch: 'a', mods: Modifiers::CMD }));
        let ctrl = Modifiers { ctrl: true, ..Modifiers::NONE };
        assert_eq!(kbd("kbd:c:ctrl+c"), Some(KeyboardMessage::Shortcut { ch: 'c', mods: ctrl }));
        let shift_cmd = Modifiers { shift: true, cmd: true, ..Modifiers::NONE };
        assert_eq!(kbd("kbd:c:shift+cmd+z"), Some(KeyboardMessage::Shortcut { ch: 'z', mods: shift_cmd }));
        // The mark is only consumed if a character remains after it.
        assert_eq!(kbd("kbd:c:+"), Some(KeyboardMessage::Shortcut { ch: '+', mods: Modifiers::CMD }));
        let shift = Modifiers { shift: true, ..Modifiers::NONE };
        assert_eq!(kbd("kbd:c:shift++"), Some(KeyboardMessage::Shortcut { ch: '+', mods: shift }));
        assert_eq!(kbd("kbd:c:cmd+"), None);
        assert_eq!(kbd("kbd:c:ab"), None);
        assert_eq!(kbd("kbd:c:"), None);
    }

    #[test]
    fn modifier_wire_prefix_order() {
        let all = Modifiers { ctrl: true, opt: true, shift: true, cmd: true };
        assert_eq!(all.wire_prefix(), "ctrl+opt+shift+cmd+");
        let (parsed, rest) = Modifiers::parse("shift+ctrl+x");
        assert_eq!(rest, "x");
        assert_eq!(parsed.wire_prefix(), "ctrl+shift+");
    }

    #[test]
    fn uuids_match_spec() {
        fn dashed(v: u128) -> String {
            let h = format!("{v:032X}");
            format!("{}-{}-{}-{}-{}", &h[0..8], &h[8..12], &h[12..16], &h[16..20], &h[20..32])
        }
        // Copied from wiki/Protocol.md.
        assert_eq!(dashed(uuids::SERVICE), "5B855ADD-EC3F-4473-B0C1-1F0FB7C6777A");
        assert_eq!(dashed(uuids::COMMAND), "232B5B42-120F-4649-AF36-3137E01105B2");
        assert_eq!(dashed(uuids::ACK), "5AF8FB1C-DD88-4886-8C51-5A2805DCB3F3");
        assert_eq!(dashed(uuids::NAME), "FB618688-1A02-413C-84E1-696CAA06FC69");
    }
}
