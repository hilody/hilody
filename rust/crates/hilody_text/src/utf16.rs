//! Helpers for UTF-16 code-unit offsets used by Dart `String` indexing.

/// Returns the number of UTF-16 code units needed to encode `s`.
///
/// Saturates at `u32::MAX` (in practice lyrics lines are far shorter).
pub fn utf16_len(s: &str) -> u32 {
    let units: usize = s.chars().map(char::len_utf16).sum();
    u32::try_from(units).unwrap_or(u32::MAX)
}

/// Returns the UTF-16 code-unit offset corresponding to UTF-8 byte index
/// `byte_idx` in `s`, or `None` if `byte_idx` is out of bounds or not on a
/// UTF-8 character boundary.
pub fn byte_to_utf16(s: &str, byte_idx: usize) -> Option<u32> {
    let prefix = s.get(..byte_idx)?;
    Some(utf16_len(prefix))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ascii_and_bmp_count_one_unit_per_char() {
        assert_eq!(utf16_len(""), 0);
        assert_eq!(utf16_len("abc"), 3);
        assert_eq!(utf16_len("夜空の星"), 4);
        assert_eq!(utf16_len("사랑해"), 3);
    }

    #[test]
    fn supplementary_plane_chars_count_two_utf16_units() {
        // U+2000B (CJK Ext B) and U+1F3B5 (musical note) each take 2 UTF-16 units.
        let s = "\u{1F3B5}\u{2000B}星";
        assert_eq!(utf16_len(s), 5);
        assert_eq!(byte_to_utf16(s, 0), Some(0));
        assert_eq!(byte_to_utf16(s, 4), Some(2));
        assert_eq!(byte_to_utf16(s, 8), Some(4));
        assert_eq!(byte_to_utf16(s, s.len()), Some(5));
        // Mid-codepoint byte index returns None.
        assert_eq!(byte_to_utf16(s, 1), None);
    }
}
