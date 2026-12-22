//! Chinese pinyin from a versioned, immutable jieba directory (`tool/dicts/`).
//!
//! Traditional text is turned into simplified only for the lookup: every offset
//! in the output points into the original line.
use std::borrow::Cow;
use std::collections::HashMap;
use std::fs;
use std::io::ErrorKind;
use std::ops::Range;
use std::path::Path;
use std::sync::RwLock;

use lindera::mode::Mode;
use lindera::segmenter::Segmenter;

use crate::engine::{self, han};
use crate::utf16::utf16_len;
use crate::{Cancel, LineReadingOut, RubyOut, SegmentOut};

pub use crate::engine::LoadError;

static ENGINE: RwLock<Option<Engine>> = RwLock::new(None);

struct Engine {
    segmenter: Segmenter,
    t2s: T2s,
}

/// Loads an unpacked `zh-jieba` directory. See [`LoadError`].
pub fn load_dictionary(path: &Path) -> Result<(), LoadError> {
    engine::install(&ENGINE, path, open)
}

fn open(path: &Path) -> Result<Engine, LoadError> {
    let dict = engine::open_dictionary(path, "zh-jieba", 2)?;
    Ok(Engine {
        segmenter: Segmenter::new(Mode::Normal, dict, None).skip_whitespace(false),
        t2s: T2s::load(path)?,
    })
}

pub fn unload() {
    engine::unload(&ENGINE);
}

pub fn read_lines(texts: &[String], cancel: &Cancel) -> crate::ReadingBatch {
    engine::read_batch(&ENGINE, texts, cancel, |line, engine| {
        read_line(line, engine?)
    })
}

/// OpenCC traditional to simplified: one longest-match pass over the phrase and
/// character tables. A phrase mapped to itself protects its characters.
struct T2s {
    chars: HashMap<char, char>,
    phrases: HashMap<String, String>,
    longest: usize,
}

/// One simplified character and the part of the original line it stands for.
struct Unit {
    bytes: Range<usize>,
    utf16: Range<u32>,
}

impl T2s {
    fn load(dir: &Path) -> Result<Self, LoadError> {
        let table = |name: &str| -> Result<Vec<(String, String)>, LoadError> {
            let text = fs::read_to_string(dir.join(name)).map_err(|e| match e.kind() {
                ErrorKind::InvalidData => LoadError::Corrupt(format!("{name} is not UTF-8")),
                _ => LoadError::Io(e),
            })?;
            text.lines()
                .map(|line| match line.split_once('\t') {
                    Some((k, v)) if !k.is_empty() && !v.is_empty() => Ok((k.into(), v.into())),
                    _ => Err(LoadError::Corrupt(format!("invalid line in {name}"))),
                })
                .collect()
        };
        let chars = table("ts_chars.tsv")?
            .into_iter()
            .filter_map(|(k, v)| Some((k.chars().next()?, v.chars().next()?)))
            .collect();
        let phrases: HashMap<String, String> = table("ts_phrases.tsv")?.into_iter().collect();
        let longest = phrases.keys().map(|k| k.chars().count()).max().unwrap_or(0);
        Ok(Self {
            chars,
            phrases,
            longest,
        })
    }

    /// The simplified line and one [`Unit`] per character of it. A phrase that
    /// changes length maps each of its characters to the whole source phrase.
    fn convert(&self, line: &str) -> (String, Vec<Unit>) {
        let chars: Vec<(usize, char)> = line.char_indices().collect();
        let byte = |i: usize| chars.get(i).map_or(line.len(), |c| c.0);
        let mut out = String::with_capacity(line.len());
        let mut units = Vec::with_capacity(chars.len());
        let (mut i, mut offset) = (0, 0);
        while i < chars.len() {
            let longest = self.longest.min(chars.len() - i);
            let phrase = (2..=longest).rev().find_map(|n| {
                let found = self.phrases.get(&line[byte(i)..byte(i + n)])?;
                Some((n, found))
            });
            let (n, replacement) = match phrase {
                Some((n, found)) => (n, Cow::Borrowed(found.as_str())),
                None => {
                    let c = chars[i].1;
                    let c = self.chars.get(&c).copied().unwrap_or(c);
                    (1, Cow::Owned(c.to_string()))
                }
            };
            let same_length = replacement.chars().count() == n;
            let whole = byte(i)..byte(i + n);
            let whole_end = offset + utf16_len(&line[whole.clone()]);
            let mut start = offset;
            for (k, c) in replacement.chars().enumerate() {
                let (bytes, utf16) = if same_length {
                    let bytes = byte(i + k)..byte(i + k + 1);
                    let end = start + utf16_len(&line[bytes.clone()]);
                    let utf16 = start..end;
                    start = end;
                    (bytes, utf16)
                } else {
                    (whole.clone(), offset..whole_end)
                };
                units.push(Unit { bytes, utf16 });
                out.push(c);
            }
            offset = whole_end;
            i += n;
        }
        (out, units)
    }
}

/// Characters read differently from the dictionary default when they stand
/// alone: particles, 曲 (a song, not "crooked") and 长 (long; "grow" only before
/// a `next` character that says so: 长得, 长出). Words such as 得到, 弯曲 or 长大
/// are one token and are not touched.
fn standalone(c: char, next: Option<char>) -> Option<&'static str> {
    match c {
        '了' => Some("le"),
        '着' => Some("zhe"),
        '的' | '地' | '得' => Some("de"),
        '曲' => Some("qǔ"),
        '长' if !matches!(next, Some('得' | '出' | '高' | '着' | '在')) => Some("cháng"),
        _ => None,
    }
}

/// The reading the dictionary has for a single character.
fn char_reading(segmenter: &Segmenter, c: char) -> Option<String> {
    let mut buf = [0; 4];
    let text: &str = c.encode_utf8(&mut buf);
    let mut tokens = segmenter.segment(Cow::Borrowed(text)).ok()?;
    let pinyin = tokens.first_mut()?.get_detail(1)?;
    (pinyin != "*" && !pinyin.contains(' ')).then(|| pinyin.to_owned())
}

/// One entry per character of a segmented word; `None` keeps the character.
fn readings(
    segmenter: &Segmenter,
    surface: &str,
    next: Option<char>,
    column: Option<&str>,
) -> Vec<Option<String>> {
    let chars: Vec<char> = surface.chars().collect();
    let column = column.filter(|p| *p != "*");
    if chars.iter().all(|c| han(*c)) {
        if let [c] = chars[..] {
            return vec![standalone(c, next).or(column).map(str::to_owned)];
        }
        if let Some(syllables) = column.map(|p| p.split(' ').collect::<Vec<_>>()) {
            if syllables.len() == chars.len() {
                return syllables.into_iter().map(|s| Some(s.to_owned())).collect();
            }
        }
    }
    chars
        .into_iter()
        .map(|c| han(c).then(|| char_reading(segmenter, c)).flatten())
        .collect()
}

fn selector(c: char) -> bool {
    matches!(c, '\u{fe00}'..='\u{fe0f}' | '\u{e0100}'..='\u{e01ef}')
}

// A space separates pinyin from its neighbours, but not from the punctuation
// that closes before it or opens after it.
pub(crate) fn spaced(prev: char, next: char) -> bool {
    !prev.is_whitespace()
        && !next.is_whitespace()
        && !"([{（【「『《〈“‘".contains(prev)
        && !",.!?;:)]}，。！？；：、…）】」』》〉”’～~".contains(next)
}

#[derive(Default)]
struct Line {
    out: LineReadingOut,
    text: String,
    // Length of `text` in UTF-16 units.
    end: u32,
    last_is_pinyin: bool,
}

impl Line {
    /// Appends one word of pinyin or one run of kept text for `src`.
    fn push(&mut self, src: Range<u32>, mut piece: &str, pinyin: bool) {
        // A variation selector belongs to the Han before it, not to the pinyin.
        if self.last_is_pinyin {
            piece = piece.trim_start_matches(selector);
            if piece.is_empty() {
                if let Some(last) = self.out.segments.last_mut() {
                    last.src_end = src.end;
                }
                return;
            }
        }
        // Inside a pair of ASCII quotes nothing separates a quote from its text.
        let quoted = self.text.matches('"').count() % 2 == 1;
        if let (Some(prev), Some(next)) = (self.text.chars().next_back(), piece.chars().next()) {
            if (pinyin || self.last_is_pinyin)
                && spaced(prev, next)
                && !(quoted && (prev == '"' || next == '"'))
            {
                self.text.push(' ');
                self.end += 1;
            }
        }
        let read_start = self.end;
        self.text.push_str(piece);
        self.end += utf16_len(piece);
        self.last_is_pinyin = pinyin;
        if piece.trim().is_empty() {
            return;
        }
        match self.out.segments.last_mut() {
            // Two words can share a source phrase that changed length.
            Some(last) if src.start < last.src_end => {
                last.src_end = last.src_end.max(src.end);
                last.read_end = self.end;
            }
            _ => self.out.segments.push(SegmentOut {
                src_start: src.start,
                src_end: src.end,
                read_start,
                read_end: self.end,
            }),
        }
    }

    fn ruby(&mut self, src: Range<u32>, syllable: &str) {
        match self.out.ruby.last_mut() {
            Some(last) if src.start < last.end => {
                last.end = last.end.max(src.end);
                last.text.push(' ');
                last.text.push_str(syllable);
            }
            _ => self.out.ruby.push(RubyOut {
                start: src.start,
                end: src.end,
                text: syllable.to_owned(),
            }),
        }
    }

    /// Adds one segmented word: syllables join into pinyin words, everything
    /// without a reading is copied from the original line.
    fn word(&mut self, source: &str, units: &[Unit], readings: &[Option<String>]) {
        let mut i = 0;
        while i < units.len() {
            let pinyin = readings.get(i).is_some_and(Option::is_some);
            let mut j = i + 1;
            while j < units.len() && readings.get(j).is_some_and(Option::is_some) == pinyin {
                j += 1;
            }
            let src = units[i].utf16.start..units[j - 1].utf16.end;
            if pinyin {
                let mut word = String::new();
                for (unit, syllable) in units[i..j].iter().zip(&readings[i..j]) {
                    let syllable = syllable.as_deref().unwrap_or_default();
                    // Pinyin orthography: xī'ān, not xīān.
                    if !word.is_empty() && syllable.starts_with(|c| "aāáǎàeēéěèoōóǒò".contains(c))
                    {
                        word.push('\'');
                    }
                    word.push_str(syllable);
                    self.ruby(unit.utf16.clone(), syllable);
                }
                self.push(src, &word, true);
            } else {
                let kept = &source[units[i].bytes.start..units[j - 1].bytes.end];
                self.push(src, kept, false);
            }
            i = j;
        }
    }
}

fn read_line(source: &str, engine: &Engine) -> Option<LineReadingOut> {
    if !source.chars().any(han) {
        return None;
    }
    let (simplified, units) = engine.t2s.convert(source);
    let mut line = Line::default();
    let (mut byte, mut index) = (0, 0);
    let kept = |line: &mut Line, range: Range<usize>, index: &mut usize| {
        let n = simplified[range].chars().count();
        line.word(source, &units[*index..*index + n], &[]);
        *index += n;
    };
    for mut token in engine
        .segmenter
        .segment(Cow::Borrowed(simplified.as_str()))
        .ok()?
    {
        // Preserve any gaps left by the segmenter.
        if byte < token.byte_start {
            kept(&mut line, byte..token.byte_start, &mut index);
        }
        let surface = simplified.get(token.byte_start..token.byte_end)?;
        let next = simplified.get(token.byte_end..)?.chars().next();
        let readings = readings(&engine.segmenter, surface, next, token.get_detail(1));
        let n = readings.len();
        line.word(source, &units[index..index + n], &readings);
        index += n;
        byte = token.byte_end;
    }
    if byte < simplified.len() {
        kept(&mut line, byte..simplified.len(), &mut index);
    }
    let mut out = line.out;
    out.text = Some(line.text);
    Some(out)
}
