//! Japanese readings from a versioned, immutable IPADIC directory.
use std::borrow::Cow;
use std::fs::{self, File};
use std::io::{ErrorKind, Read, Seek, SeekFrom};
use std::path::Path;
use std::sync::RwLock;

use lindera::dictionary::{Dictionary, DictionaryBuilder};
use lindera::mode::Mode;
use lindera::segmenter::Segmenter;

use crate::kana::{aligned_romaji, KanaToken};
use crate::utf16::utf16_len;
use crate::{Cancel, LineReadingOut, RubyOut, SegmentOut};

pub use lindera::dictionary::core::metadata::DICTIONARY_FORMAT_VERSION;

static ENGINE: RwLock<Option<Segmenter>> = RwLock::new(None);

#[derive(Debug)]
pub enum LoadError {
    DictCrashed,
    Io(std::io::Error),
    Corrupt(String),
}

/// Install a dictionary atomically. Never write to mapped files in place.
/// A process abort leaves a marker specific to this version, so another
/// version can still load. A normal failure leaves the old engine intact.
pub fn load_dictionary(path: &Path) -> Result<(), LoadError> {
    // Phase 3 verifies the signature and SHA-256. Avoid a full table scan and catch panics per line.
    let mut engine = ENGINE.write().unwrap_or_else(|e| e.into_inner());
    let mut name = path
        .file_name()
        .ok_or_else(|| LoadError::Corrupt("missing directory name".into()))?
        .to_owned();
    name.push(".loading");
    let marker = path.with_file_name(name);
    File::create_new(&marker).map_err(|e| match e.kind() {
        ErrorKind::AlreadyExists => LoadError::DictCrashed,
        _ => LoadError::Io(e),
    })?;
    let result = std::panic::catch_unwind(|| open(path))
        .unwrap_or_else(|_| Err(LoadError::Corrupt("invalid IPADIC data".into())));
    fs::remove_file(marker).map_err(LoadError::Io)?;
    *engine = Some(result?);
    Ok(())
}

fn open(path: &Path) -> Result<Segmenter, LoadError> {
    let dict = Dictionary::load_from_path_with_options(path, true).map_err(|e| match e.kind() {
        lindera::error::LinderaErrorKind::Io => LoadError::Io(std::io::Error::other(e)),
        _ => LoadError::Corrupt(e.to_string()),
    })?;
    if dict.metadata.name != "ipadic" || !valid_tables(&dict, path).map_err(LoadError::Io)? {
        return Err(LoadError::Corrupt("invalid IPADIC tables".into()));
    }
    // Compile the small, bundled CSV once per load. This keeps corrections
    // independent of downloaded packs and uses the same schema as the mmap.
    // Single kanji have higher costs so they don't split common compounds.
    let user = DictionaryBuilder::new((*dict.metadata).clone())
        .build_user_dict_from_reader(&include_bytes!("../data/ja_user_dict.csv")[..])
        .map_err(|e| LoadError::Corrupt(e.to_string()))?;
    Ok(Segmenter::new(Mode::Normal, dict, Some(user)).skip_whitespace(false))
}

// Lindera validates trie and matrix headers but reads the headerless tables
// lazily. Check their final records without faulting the whole mmap into RAM.
// The installer verifies the digest before publishing the directory.
fn valid_tables(dict: &Dictionary, path: &Path) -> std::io::Result<bool> {
    let table = &dict.prefix_dictionary;
    let count = table.word_count();
    let index = table.words_idx_data();
    let mut last = [0; 4];
    let mut file = File::open(path.join("dict.valsidx"))?;
    if count == 0 || !index.len().is_multiple_of(4)
        || count.checked_mul(10) != Some(table.vals_data.len()) // u32 id + three 16-bit fields
        || file.metadata()?.len() < 4
    {
        return Ok(false);
    }
    file.seek(SeekFrom::End(-4))?;
    file.read_exact(&mut last)?;
    Ok(u32::from_le_bytes(last) as usize == count && dict.word_details(count - 1).len() >= 8)
}

pub fn unload() {
    *ENGINE.write().unwrap_or_else(|e| e.into_inner()) = None;
}

pub fn read_lines(texts: &[String], cancel: &Cancel) -> crate::ReadingBatch {
    with_engine(|engine| crate::ReadingBatch {
        used_dictionary: engine.is_some(),
        lines: crate::read_lines_with(texts, cancel, |line| read_line(line, engine)),
    })
}

fn with_engine<T>(batch: impl FnOnce(Option<&Segmenter>) -> T) -> T {
    let engine = ENGINE.read().unwrap_or_else(|e| e.into_inner());
    batch(engine.as_ref())
}

fn kanji(c: char) -> bool {
    matches!(c as u32, 0x3005 | 0x3007 | 0x3400..=0x4dbf | 0x4e00..=0x9fff | 0xf900..=0xfaff | 0x20000..=0x323af)
}

// Latin letters in lyrics, including accented and fullwidth forms.
fn latin_letter(c: char) -> bool {
    c.is_ascii_alphabetic()
        || (c.is_alphabetic()
            && matches!(c as u32,
            0x00c0..=0x024f | 0x1e00..=0x1eff | 0x2c60..=0x2c7f |
            0xa720..=0xa7ff | 0xab30..=0xab6f | 0xff21..=0xff3a | 0xff41..=0xff5a))
}

fn japanese(c: char) -> bool {
    kanji(c) || matches!(c, 'ぁ'..='ゖ' | 'ゝ'..='ゞ' | 'ァ'..='ヺ' | 'ー'..='ヾ' | 'ｦ'..='ﾟ')
}

fn hiragana(c: char) -> char {
    if ('ァ'..='ヶ').contains(&c) {
        char::from_u32(c as u32 - 0x60).unwrap_or(c)
    } else {
        c
    }
}

// Anchor the kanji runs to the intervening kana, including both ends.
// If spelling and reading disagree, omit the annotation rather than place
// ruby over okurigana.
fn annotate(surface: &str, reading: &str, start: u32) -> Option<Vec<RubyOut>> {
    if reading.chars().any(kanji) {
        return None;
    }
    let spelling: String = surface.chars().map(hiragana).collect();
    let yomi: String = reading.chars().map(hiragana).collect();
    let mut rest = spelling.as_str();
    let mut sound = yomi.as_str();
    let mut offset = start;
    let mut ruby = Vec::new();
    while !rest.is_empty() {
        let kana = rest.trim_start_matches(kanji);
        let run = &rest[..rest.len() - kana.len()];
        rest = kana.trim_start_matches(|c| !kanji(c));
        let anchor = &kana[..kana.len() - rest.len()];
        if !run.is_empty() {
            let end = offset + utf16_len(run);
            let len = if rest.is_empty() {
                sound.strip_suffix(anchor)?.len()
            } else {
                sound
                    .char_indices()
                    .skip(1)
                    .find(|(i, _)| sound[*i..].starts_with(anchor))?
                    .0
            };
            if len == 0 {
                return None;
            }
            ruby.push(RubyOut {
                start: offset,
                end,
                text: sound[..len].into(),
            });
            offset = end;
            sound = &sound[len..];
        }
        sound = sound.strip_prefix(anchor)?;
        offset += utf16_len(anchor);
    }
    sound.is_empty().then_some(ruby)
}

fn read_line(line: &str, engine: Option<&Segmenter>) -> Option<LineReadingOut> {
    if !line.chars().any(japanese) {
        return None;
    }
    let mut ruby = Vec::new();
    let mut words = Vec::new();
    let mut cursor = 0;
    let mut offset = 0;
    if let Some(engine) = engine {
        for mut token in engine.segment(Cow::Borrowed(line)).ok()? {
            // Preserve any gaps left by the segmenter.
            if cursor < token.byte_start {
                let gap = line.get(cursor..token.byte_start)?;
                words.push((gap, Cow::Borrowed(gap), false));
                offset += utf16_len(gap);
            }
            let surface = line.get(token.byte_start..token.byte_end)?;
            let particle = token.get_detail(0) == Some("助詞");
            let mut reading = Cow::Borrowed(surface);
            if surface.chars().any(japanese) {
                // IPADIC can treat 君 after a Latin lyric as a name suffix (kun).
                let yomi = if surface == "君" && line[..token.byte_start].ends_with(latin_letter) {
                    Some("キミ")
                } else {
                    token.get_detail(7).filter(|s| !s.is_empty() && *s != "*")
                };
                if let Some(yomi) = yomi {
                    if surface.chars().any(kanji) {
                        ruby.extend(annotate(surface, yomi, offset).unwrap_or_default());
                    }
                    let mut romaji_input = yomi.to_owned();
                    // Preserve spelling for ruby and long vowels. IPADIC also
                    // marks particle sounds inside greetings and compounds.
                    if let Some(sound) = token.get_detail(8) {
                        if romaji_input.chars().count() == sound.chars().count() {
                            romaji_input = romaji_input
                                .chars()
                                .zip(sound.chars())
                                .map(|(r, p)| match (r, p) {
                                    ('ハ', 'ワ') | ('ヘ', 'エ') => p,
                                    _ => r,
                                })
                                .collect();
                        }
                    }
                    reading = Cow::Owned(romaji_input);
                }
            }
            words.push((surface, reading, particle && matches!(surface, "は" | "へ")));
            cursor = token.byte_end;
            offset += utf16_len(surface);
        }
    }
    if cursor < line.len() {
        let tail = &line[cursor..];
        words.push((tail, Cow::Borrowed(tail), false));
    }
    let tokens: Vec<_> = words
        .iter()
        .map(|(_, text, is_particle)| KanaToken {
            text,
            is_particle: *is_particle,
        })
        .collect();
    let (text, ends) = aligned_romaji(&tokens);
    let mut segments = Vec::new();
    let (mut src_start, mut src_end, mut read_start) = (0, 0, 0);
    for ((surface, _, _), read_end) in words.into_iter().zip(ends) {
        src_end += utf16_len(surface);
        let Some(read_end) = read_end else { continue };
        if read_end > read_start && !surface.trim().is_empty() {
            segments.push(SegmentOut {
                src_start,
                src_end,
                read_start,
                read_end,
            });
        }
        src_start = src_end;
        read_start = read_end;
    }
    Some(LineReadingOut {
        ruby,
        text: Some(text),
        segments,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc::{channel, RecvTimeoutError};
    use std::time::Duration;

    #[test]
    fn unload_waits_between_lines_of_one_batch() {
        let (started, start) = channel();
        let (finished, finish) = channel();
        let (handle, join) = channel();
        crate::AFTER_LINE.set(Some(Box::new(move || {
            assert!(ENGINE.try_write().is_err(), "lock dropped between lines");
            let worker = std::thread::spawn(move || {
                started.send(()).expect("started");
                unload();
                finished.send(()).expect("finished");
            });
            start.recv().expect("unload thread running");
            assert_eq!(
                finish.recv_timeout(Duration::from_millis(100)),
                Err(RecvTimeoutError::Timeout)
            );
            handle.send((worker, finish)).expect("thread handle");
        })));
        let batch = read_lines(&["あ".into(), "い".into()], &Cancel::new());
        assert_eq!(batch.lines.len(), 2);
        assert!(batch.lines.iter().all(Option::is_some));
        let (worker, finish) = join.recv().expect("hook ran");
        finish
            .recv_timeout(Duration::from_secs(5))
            .expect("unlocked");
        worker.join().expect("unload completed");
    }
}
