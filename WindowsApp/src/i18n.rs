//! Text in the user's Windows display language. English is the key, and the
//! fallback for anything `strings.rs` doesn't have.

use std::sync::OnceLock;

use crate::strings::STRINGS;

/// Column of `STRINGS` in use, or `None` for English.
static COLUMN: OnceLock<Option<usize>> = OnceLock::new();

/// Picks the language, once, from the Windows LANGID of the display language.
pub fn set_language(langid: u16) {
    let _ = COLUMN.set(column(langid));
}

/// The column for a LANGID. Its low 10 bits are the language, the rest the region.
fn column(langid: u16) -> Option<usize> {
    match langid & 0x3ff {
        0x12 => Some(0),
        0x11 => Some(1),
        // Simplified: mainland China, Singapore. Traditional has no translation yet.
        0x04 if matches!(langid, 0x0804 | 0x1004 | 0x0004) => Some(2),
        0x0a => Some(3),
        0x0c => Some(4),
        0x07 => Some(5),
        0x16 => Some(6),
        _ => None,
    }
}

fn lookup(text: &'static str, column: Option<usize>) -> &'static str {
    column
        .and_then(|column| STRINGS.iter().find(|(english, _)| *english == text).map(|(_, translations)| translations[column]))
        .unwrap_or(text)
}

/// `text` in the user's language.
pub fn tr(text: &'static str) -> &'static str {
    lookup(text, COLUMN.get().copied().flatten())
}

/// `text` in the user's language, with `{0}`, `{1}`… filled in.
pub fn trf(text: &'static str, args: &[&str]) -> String {
    fill(tr(text), args)
}

/// One pass, so a computer name that contains `{1}` stays as it is.
fn fill(text: &str, args: &[&str]) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(open) = rest.find('{') {
        out.push_str(&rest[..open]);
        let tail = &rest[open..];
        let arg = tail.find('}').and_then(|close| Some((close, args.get(tail[1..close].parse::<usize>().ok()?)?)));
        match arg {
            Some((close, value)) => {
                out.push_str(value);
                rest = &tail[close + 1..];
            }
            None => {
                out.push('{');
                rest = &tail[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn picks_the_language() {
        assert_eq!(column(0x0412), Some(0)); // ko-KR
        assert_eq!(column(0x0804), Some(2)); // zh-CN
        assert_eq!(column(0x0404), None); // zh-TW
        assert_eq!(column(0x080a), Some(3)); // es-MX
        assert_eq!(column(0x0416), Some(6)); // pt-BR
        assert_eq!(column(0x0409), None); // en-US
    }

    #[test]
    fn fills_in_arguments_once() {
        assert_eq!(fill("“{1}” / {0} / {2} {", &["{1}", "PC"]), "“PC” / {1} / {2} {");
    }

    #[test]
    fn unknown_text_stays_english() {
        assert_eq!(lookup("Not in the table", Some(0)), "Not in the table");
    }

    #[test]
    fn translations_keep_their_placeholders() {
        for (english, translations) in STRINGS {
            for text in translations {
                for placeholder in ["{0}", "{1}"] {
                    assert_eq!(text.matches(placeholder).count(), english.matches(placeholder).count(), "{text}");
                }
            }
        }
    }

    /// Every `tr("…")` and `trf("…")` in the app has a row in the table.
    #[test]
    fn every_text_is_translated() {
        let sources = [include_str!("win/app.rs"), include_str!("win/mod.rs"), include_str!("win/input.rs")];
        let mut count = 0;
        for source in sources {
            for (start, _) in source.match_indices("tr(").chain(source.match_indices("trf(")) {
                let Some(open) = source[start..].find('(').map(|i| start + i + 1) else { continue };
                let Some(literal) = source[open..].trim_start().strip_prefix('"') else { continue };
                let text = literal[..literal.find('"').unwrap()].replace("\\n", "\n");
                assert!(STRINGS.iter().any(|(english, _)| *english == text), "no translation: {text}");
                count += 1;
            }
        }
        assert!(count > 25);
    }
}
