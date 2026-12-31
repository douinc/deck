//! What an update is and whether to trust it. `win/updater.rs` fetches and
//! installs it.
//!
//! Each release carries `Deck-windows-update.txt`, two lines: the version and
//! an Ed25519 signature in hex. The signature covers `deck-windows <version>\n`
//! followed by the bytes of Deck.exe, so neither the program nor its version
//! can be swapped. `scripts/publish-updates.py` writes it.

use ed25519_compact::{PublicKey, Signature};

/// The same key as `SUPublicEDKey` in `project.yml` (in Base64 there).
const PUBLIC_KEY: &str = "6315c120221d626f3f5f1fdd66c824844e483198f309d93770747a6ef59d686b";

#[derive(Debug, PartialEq)]
pub struct Manifest {
    pub version: String,
    signature: [u8; 64],
}

impl Manifest {
    pub fn parse(text: &str) -> Option<Manifest> {
        let mut lines = text.lines().map(str::trim);
        let version = lines.next()?;
        numbers(version)?;
        let signature = hex(lines.next()?)?;
        Some(Manifest { version: version.into(), signature })
    }

    pub fn is_newer_than(&self, current: &str) -> bool {
        numbers(&self.version) > numbers(current)
    }

    /// The file name of Deck.exe in this version's GitHub release.
    pub fn asset(&self) -> String {
        format!("Deck-{}-windows-x64.exe", self.version)
    }

    pub fn matches(&self, exe: &[u8]) -> bool {
        self.verify(exe, PUBLIC_KEY)
    }

    fn verify(&self, exe: &[u8], key: &str) -> bool {
        let Some(key) = hex(key) else { return false };
        let mut signed = format!("deck-windows {}\n", self.version).into_bytes();
        signed.extend_from_slice(exe);
        PublicKey::new(key).verify(signed, &Signature::new(self.signature)).is_ok()
    }
}

/// `1.2.3` as numbers; `None` for anything else.
fn numbers(version: &str) -> Option<[u32; 3]> {
    let parts: Vec<u32> = version.split('.').map(|part| part.parse().ok()).collect::<Option<_>>()?;
    parts.try_into().ok()
}

fn hex<const N: usize>(text: &str) -> Option<[u8; N]> {
    if !text.is_ascii() || text.len() != N * 2 {
        return None;
    }
    let mut bytes = [0; N];
    for (i, byte) in bytes.iter_mut().enumerate() {
        *byte = u8::from_str_radix(&text[i * 2..i * 2 + 2], 16).ok()?;
    }
    Some(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Made with Sparkle's `sign_update` and Deck's key, over "hello" as the program.
    const SIGNED: &str = "0.0.1\nfa356cdcf8dcb9fa3ed3a88c0a9a82877ffbe5934799ddc0693828534fcd0a06d644668c9d9741144cc1cfea259910ef2e736ee21d30eec1e4904adedacaf60e\n";

    #[test]
    fn accepts_only_what_was_signed() {
        let manifest = Manifest::parse(SIGNED).unwrap();
        assert!(manifest.matches(b"hello"));
        assert!(!manifest.matches(b"hellO"));
        assert!(!manifest.matches(b""));
        // An old program can't be passed off as a new version
        let renamed = Manifest::parse(&SIGNED.replacen("0.0.1", "9.0.0", 1)).unwrap();
        assert!(!renamed.matches(b"hello"));
        assert!(!manifest.verify(b"hello", &"11".repeat(32)));
    }

    #[test]
    fn compares_versions_as_numbers() {
        let newer = |version: &str, current| Manifest { version: version.into(), signature: [0; 64] }.is_newer_than(current);
        assert!(newer("2.10.0", "2.9.9") && newer("3.0.0", "2.9.9"));
        assert!(!newer("2.5.1", "2.5.1") && !newer("2.5.0", "2.5.1"));
    }

    #[test]
    fn rejects_malformed_manifests() {
        let signature = "0".repeat(128);
        for text in ["", "2.5.1", "<!DOCTYPE html>", "2.5.1\nzz"] {
            assert_eq!(Manifest::parse(text), None, "{text}");
        }
        assert_eq!(Manifest::parse(&format!("../../x\n{signature}")), None);
        assert_eq!(Manifest::parse(&format!("2.5\n{signature}")), None);
        assert!(Manifest::parse(&format!("2.5.1\r\n{signature}\r\n")).is_some());
    }
}
