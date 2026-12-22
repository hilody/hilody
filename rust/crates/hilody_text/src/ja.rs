//! Japanese readings from a versioned, immutable IPADIC directory.
use std::borrow::Cow;
use std::path::Path;
use std::sync::RwLock;

use lindera::dictionary::DictionaryBuilder;
use lindera::mode::Mode;
use lindera::segmenter::Segmenter;

use crate::engine::{self, han as kanji};
use crate::kana::{aligned_romaji, KanaToken};
use crate::utf16::utf16_len;
use crate::zh::spaced;
use crate::{Cancel, LineReadingOut, RubyOut, SegmentOut};

pub use crate::engine::LoadError;
pub use lindera::dictionary::core::metadata::DICTIONARY_FORMAT_VERSION;

static ENGINE: RwLock<Option<Segmenter>> = RwLock::new(None);

/// Loads an unpacked IPADIC directory. See [`LoadError`].
pub fn load_dictionary(path: &Path) -> Result<(), LoadError> {
    engine::install(&ENGINE, path, open)
}

fn open(path: &Path) -> Result<Segmenter, LoadError> {
    let dict = engine::open_dictionary(path, "ipadic", 8)?;
    // Compile the small, bundled CSV once per load. This keeps corrections
    // independent of downloaded packs and uses the same schema as the mmap.
    // Single kanji have higher costs so they don't split common compounds.
    let user = DictionaryBuilder::new((*dict.metadata).clone())
        .build_user_dict_from_reader(&include_bytes!("../data/ja_user_dict.csv")[..])
        .map_err(|e| LoadError::Corrupt(e.to_string()))?;
    Ok(Segmenter::new(Mode::Normal, dict, Some(user)).skip_whitespace(false))
}

pub fn unload() {
    engine::unload(&ENGINE);
}

pub fn read_lines(texts: &[String], cancel: &Cancel) -> crate::ReadingBatch {
    engine::read_batch(&ENGINE, texts, cancel, read_line)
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

// IPADIC parts of speech written as one word with what they follow.
fn attaches(surface: &str, pos: &str, sub: &str, base: &str) -> bool {
    match (pos, sub) {
        ("助詞", "接続助詞") => matches!(surface, "て" | "で" | "ば" | "ちゃ" | "じゃ"),
        ("動詞" | "形容詞" | "名詞", "接尾") => true,
        // Contracted auxiliaries after て, in any of their forms.
        ("動詞", "非自立") => matches!(
            base,
            "てる" | "でる" | "てく" | "とく" | "どく" | "ちゃう" | "じゃう"
        ),
        _ => false,
    }
}

// What a token's neighbour needs to know about it.
#[derive(Default)]
struct Pos {
    pos: String,
    sub: String,
    form: String,
}

// Whether `token` is written as one word with the `last` one. `kind` is the
// conjugation type: the copula (特殊・ダ) is a word, the past だ of 読んだ
// (特殊・タ) is not.
fn joins(last: &Pos, surface: &str, pos: &str, sub: &str, kind: &str, base: &str) -> bool {
    if last.pos == "接頭詞" {
        return surface.chars().any(japanese);
    }
    if pos == "助動詞" {
        // After て too: 待ってます.
        return (matches!(last.pos.as_str(), "動詞" | "形容詞" | "助動詞")
            || last.sub == "接続助詞")
            && kind != "特殊・ダ"
            && !matches!(base, "です" | "らしい" | "べし");
    }
    // Compound verbs, numbers, and particles that are part of a form.
    // Two independent verbs (繋ぎ歩く) stay two words.
    (last.pos == "動詞"
        && last.form == "連用形"
        && pos == "動詞"
        && sub == "非自立"
        && base != "ござる")
        || (last.sub == "数" && sub == "数")
        || (sub == "並立助詞" && matches!(surface, "たり" | "だり"))
        || (sub == "接続助詞" && matches!(surface, "ながら" | "つつ" | "たって"))
        || attaches(surface, pos, sub, base)
}

// Whether a space goes between the romaji of `prev` and of `next`.
fn spaced_romaji(prev: &str, next: &str) -> bool {
    let (Some(a), Some(b)) = (prev.chars().next_back(), next.chars().next()) else {
        return false;
    };
    // Between two runs that are not Japanese the line is kept as written.
    (japanese(a) || japanese(b))
        && spaced(a, b)
        && !"\"'・〜｡｣､".contains(b)
        && !"\"'｢\u{200d}".contains(a)
        && !matches!(b, '\u{200d}' | '\u{fe00}'..='\u{fe0f}')
}

// The first `units` UTF-16 units of `text`, and the rest.
fn split_utf16(text: &str, units: u32) -> (&str, &str) {
    let mut seen = 0;
    let at = text.char_indices().find(|(_, c)| {
        let reached = seen >= units;
        seen += c.len_utf16() as u32;
        reached
    });
    text.split_at(at.map_or(text.len(), |(i, _)| i))
}

fn read_line(line: &str, engine: Option<&Segmenter>) -> Option<LineReadingOut> {
    if !line.chars().any(japanese) {
        return None;
    }
    let mut ruby = Vec::new();
    let mut words = Vec::new();
    let mut cursor = 0;
    let mut offset = 0;
    let mut last = Pos::default();
    // Latin letters and digits are never part of the Japanese word after them.
    let mut after_latin = false;
    if let Some(engine) = engine {
        for mut token in engine.segment(Cow::Borrowed(line)).ok()? {
            // Preserve any gaps left by the segmenter.
            if cursor < token.byte_start {
                let gap = line.get(cursor..token.byte_start)?;
                words.push((gap, Cow::Borrowed(gap), false, false));
                offset += utf16_len(gap);
                last = Pos::default();
                after_latin = false;
            }
            let surface = line.get(token.byte_start..token.byte_end)?;
            let pos = token.get_detail(0).unwrap_or_default().to_owned();
            let sub = token.get_detail(1).unwrap_or_default().to_owned();
            let after_te = line[..token.byte_start].ends_with(['て', 'で']);
            let base = token.get_detail(6).unwrap_or_default();
            // 歩いてく is split as て + く.
            let teku = base == "く" && sub == "非自立" && after_te;
            let kind = token.get_detail(4).unwrap_or_default().to_owned();
            let form = token.get_detail(5).unwrap_or_default().to_owned();
            let base = token.get_detail(6).unwrap_or_default();
            let attach = !after_latin && (teku || joins(&last, surface, &pos, &sub, &kind, base));
            let particle = pos == "助詞";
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
            after_latin = reading.chars().next_back().is_some_and(|c| {
                latin_letter(c) || c.is_ascii_digit() || ('０'..='９').contains(&c)
            });
            last = Pos { pos, sub, form };
            let wa = particle && matches!(surface, "は" | "へ");
            words.push((surface, reading, wa, attach));
            cursor = token.byte_end;
            offset += utf16_len(surface);
        }
    }
    if cursor < line.len() {
        let tail = &line[cursor..];
        words.push((tail, Cow::Borrowed(tail), false, false));
    }
    let tokens: Vec<_> = words
        .iter()
        .map(|(_, text, is_particle, _)| KanaToken {
            text,
            is_particle: *is_particle,
        })
        .collect();
    let (joined, ends) = aligned_romaji(&tokens);
    // With a dictionary the romaji is spaced by word; without one the word
    // boundaries are unknown.
    let by_word = engine.is_some();
    let mut text = String::with_capacity(joined.len());
    let mut rest = joined.as_str();
    let mut segments: Vec<SegmentOut> = Vec::new();
    let (mut src_start, mut src_end, mut end, mut copied) = (0, 0, 0, 0);
    // The first word of the group that ends at the next known boundary.
    let mut first = 0;
    for (i, ((surface, _, _, _), read_end)) in words.iter().zip(ends).enumerate() {
        src_end += utf16_len(surface);
        let Some(read_end) = read_end else { continue };
        let (mut piece, tail) = split_utf16(rest, read_end - copied);
        (rest, copied) = (tail, read_end);
        let (next, _, _, attach) = &words[first];
        if by_word
            && first > 0
            && !attach
            && !piece.is_empty()
            && spaced_romaji(words[first - 1].0, next)
        {
            // The apostrophe after ん is not needed across a space.
            if words[first - 1].1.ends_with(['ん', 'ン', 'ﾝ']) {
                if text.ends_with('\'') {
                    text.pop();
                    end -= 1;
                    if let Some(segment) = segments.last_mut() {
                        segment.read_end = end;
                    }
                }
                piece = piece.strip_prefix('\'').unwrap_or(piece);
            }
            text.push(' ');
            end += 1;
        }
        let read_start = end;
        text.push_str(piece);
        end += utf16_len(piece);
        if end > read_start && !surface.trim().is_empty() {
            segments.push(SegmentOut {
                src_start,
                src_end,
                read_start,
                read_end: end,
            });
        }
        src_start = src_end;
        first = i + 1;
    }
    text.push_str(rest);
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
