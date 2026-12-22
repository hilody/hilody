//! On-device lyrics transliteration engine (no FFI, no `unsafe`).
//!
//! All character offsets in [`RubyOut`] and [`SegmentOut`] are UTF-16 code-unit
//! indices into the corresponding input or reading strings, matching Dart's
//! `RubySpan` and `ReadingSegment` models.

pub mod cancel;
mod engine;
pub mod ja;
pub mod kana;
pub mod ko;
pub mod utf16;
pub mod zh;

use std::panic::{catch_unwind, AssertUnwindSafe};

pub use cancel::Cancel;

/// Crate version reported by `hilody_bridge::api::native_info::native_versions`.
pub const CRATE_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Version of the readings this engine produces; stored ones of another
/// version are read again. `tests/reading_version.rs` fails when the output
/// changes without it.
pub const READING_VERSION: u32 = 3;

/// Languages supported by the on-device transliteration engine.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Lang {
    Ja,
    Zh,
    Ko,
}

/// Phonetic annotation positioned above `[start, end)` (UTF-16 code units) of
/// the input line.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RubyOut {
    pub start: u32,
    pub end: u32,
    pub text: String,
}

/// Alignment between `[src_start, src_end)` of the input line and
/// `[read_start, read_end)` of [`LineReadingOut::text`] (all UTF-16 code units).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SegmentOut {
    pub src_start: u32,
    pub src_end: u32,
    pub read_start: u32,
    pub read_end: u32,
}

/// Transliteration result for a single lyrics line.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct LineReadingOut {
    pub ruby: Vec<RubyOut>,
    pub text: Option<String>,
    pub segments: Vec<SegmentOut>,
}

/// Snapshot of one batch. Only a loaded Japanese or Chinese engine uses a dictionary.
#[derive(Debug, PartialEq, Eq)]
pub struct ReadingBatch {
    pub lines: Vec<Option<LineReadingOut>>,
    pub used_dictionary: bool,
}

const MAX_LINE_BYTES: usize = 4096;

/// Produces transliteration readings for each line in `texts` for `lang`.
///
/// Checks `cancel` between lines; once cancelled, remaining lines are left as
/// `None` without processing them. A failure or unexpected panic while reading
/// a single line yields `None` for that line rather than aborting the batch.
pub fn read_lines(texts: &[String], lang: Lang, cancel: &Cancel) -> ReadingBatch {
    let lines = match lang {
        Lang::Ja => return ja::read_lines(texts, cancel),
        Lang::Zh => return zh::read_lines(texts, cancel),
        Lang::Ko => read_lines_with(texts, cancel, ko::romanize_line),
    };
    ReadingBatch {
        lines,
        used_dictionary: false,
    }
}

fn read_lines_with<F>(
    texts: &[String],
    cancel: &Cancel,
    mut read_one: F,
) -> Vec<Option<LineReadingOut>>
where
    F: FnMut(&str) -> Option<LineReadingOut>,
{
    let mut out = Vec::with_capacity(texts.len());
    for line in texts {
        if cancel.is_cancelled() {
            out.resize(texts.len(), None);
            break;
        }
        if line.len() > MAX_LINE_BYTES {
            out.push(None);
            continue;
        }
        let reading = catch_unwind(AssertUnwindSafe(|| read_one(line)))
            .ok()
            .flatten();
        out.push(reading);
        #[cfg(test)]
        if let Some(hook) = AFTER_LINE.take() {
            hook();
        }
    }
    out
}

#[cfg(test)]
thread_local! {
    static AFTER_LINE: std::cell::Cell<Option<Box<dyn FnOnce()>>> = const { std::cell::Cell::new(None) };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn read_lines_preserves_batch_length() {
        let texts = vec!["hello".to_string(), "".to_string(), "사랑해".to_string()];
        let out = read_lines(&texts, Lang::Ja, &Cancel::new()).lines;
        assert_eq!(out.len(), 3);
        assert!(out.iter().all(Option::is_none));
    }

    #[test]
    fn line_limit_preserves_neighbors_and_counts_utf8_bytes() {
        let line = "あ".repeat(1365);
        let texts = [
            line.clone(),
            format!("{line}a"),
            format!("{line}ab"),
            "あ".into(),
        ];
        let batch = read_lines(&texts, Lang::Ja, &Cancel::new());
        assert_eq!(
            batch.lines.iter().map(Option::is_some).collect::<Vec<_>>(),
            [true, true, false, true]
        );
    }

    #[test]
    fn cancel_stops_between_lines() {
        let cancel = Cancel::new();
        let texts: Vec<String> = (0..5).map(|i| format!("line {i}")).collect();
        let mut visited = 0usize;
        let out = read_lines_with(&texts, &cancel, |line| {
            visited += 1;
            if visited == 2 {
                cancel.cancel();
            }
            Some(LineReadingOut {
                ruby: Vec::new(),
                text: Some(line.to_string()),
                segments: Vec::new(),
            })
        });
        assert_eq!(visited, 2);
        assert_eq!(out.len(), 5);
        assert!(out[0].is_some());
        assert!(out[1].is_some());
        assert!(out[2].is_none());
        assert!(out[3].is_none());
        assert!(out[4].is_none());
    }

    #[test]
    fn panic_in_one_line_returns_none_and_continues() {
        let texts = vec!["ok1".to_string(), "boom".to_string(), "ok2".to_string()];
        let out = read_lines_with(&texts, &Cancel::new(), |line| {
            assert_ne!(line, "boom", "simulated line bug");
            Some(LineReadingOut {
                ruby: Vec::new(),
                text: Some(line.to_string()),
                segments: Vec::new(),
            })
        });
        assert_eq!(out.len(), 3);
        assert_eq!(out[0].as_ref().and_then(|r| r.text.as_deref()), Some("ok1"));
        assert!(out[1].is_none());
        assert_eq!(out[2].as_ref().and_then(|r| r.text.as_deref()), Some("ok2"));
    }
}
