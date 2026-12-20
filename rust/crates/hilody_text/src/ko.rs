//! Korean Revised Romanization (국어의 로마자 표기법) with standard
//! phonological rules (표준 발음법).
//!
//! Clean-room implementation based on the Revised Romanization rules and the
//! phonological rule set documented by `koroman` (MIT; see `NOTICE`).
//!
//! Korean readings never emit ruby annotations; they produce the romanized
//! `text` line and word-level UTF-16 `segments` aligning each contiguous Hangul
//! run in the source line to its romanized output.

use crate::utf16::utf16_len;
use crate::{LineReadingOut, SegmentOut};

const HANGUL_BASE: u32 = 0xAC00;
const HANGUL_END: u32 = 0xD7A3;
const VOWEL_COUNT: u32 = 21;
const TAIL_COUNT: u32 = 28;
const LEAD_STRIDE: u32 = VOWEL_COUNT * TAIL_COUNT;

// Choseong (initial consonants, 0..19) referenced by phonological rules.
const L_G: u8 = 0; // ㄱ
const L_KK: u8 = 1; // ㄲ
const L_N: u8 = 2; // ㄴ
const L_D: u8 = 3; // ㄷ
const L_R: u8 = 5; // ㄹ
const L_M: u8 = 6; // ㅁ
const L_B: u8 = 7; // ㅂ
const L_S: u8 = 9; // ㅅ
const L_SS: u8 = 10; // ㅆ
const L_IEUNG: u8 = 11; // ㅇ
const L_J: u8 = 12; // ㅈ
const L_CH: u8 = 14; // ㅊ
const L_K: u8 = 15; // ㅋ
const L_T: u8 = 16; // ㅌ
const L_P: u8 = 17; // ㅍ
const L_H: u8 = 18; // ㅎ

// Jungseong (vowels, 0..21)
const V_I: u8 = 20; // ㅣ
const V_YEO: u8 = 6; // ㅕ

// Jongseong (final consonants / batchim, 0..28)
const T_NONE: u8 = 0;
const T_G: u8 = 1; // ㄱ
const T_KK: u8 = 2; // ㄲ
const T_GS: u8 = 3; // ㄳ
const T_N: u8 = 4; // ㄴ
const T_NJ: u8 = 5; // ㄵ
const T_NH: u8 = 6; // ㄶ
const T_D: u8 = 7; // ㄷ
const T_L: u8 = 8; // ㄹ
const T_LG: u8 = 9; // ㄺ
const T_LM: u8 = 10; // ㄻ
const T_LB: u8 = 11; // ㄼ
const T_LS: u8 = 12; // ㄽ
const T_LT: u8 = 13; // ㄾ
const T_LP: u8 = 14; // ㄿ
const T_LH: u8 = 15; // ㅀ
const T_M: u8 = 16; // ㅁ
const T_B: u8 = 17; // ㅂ
const T_BS: u8 = 18; // ㅄ
const T_S: u8 = 19; // ㅅ
const T_SS: u8 = 20; // ㅆ
const T_NG: u8 = 21; // ㅇ
const T_J: u8 = 22; // ㅈ
const T_CH: u8 = 23; // ㅊ
const T_K: u8 = 24; // ㅋ
const T_T: u8 = 25; // ㅌ
const T_P: u8 = 26; // ㅍ
const T_H: u8 = 27; // ㅎ

const LEAD_ROMAN: [&str; 19] = [
    "g", "kk", "n", "d", "tt", "r", "m", "b", "pp", "s", "ss", "", "j", "jj", "ch", "k", "t", "p",
    "h",
];

const VOWEL_ROMAN: [&str; 21] = [
    "a", "ae", "ya", "yae", "eo", "e", "yeo", "ye", "o", "wa", "wae", "oe", "yo", "u", "wo", "we",
    "wi", "yu", "eu", "ui", "i",
];

/// Compound-final / second-element Hangul prefixes that reliably take ㄴ-insertion
/// (니은 첨가, 표준 발음법 제29항) when preceded by a consonant-final syllable.
const NIEUN_INSERT_SUFFIXES: &[&str] =
    &["잎", "여울", "여름", "연필", "이불", "요기", "여우", "열차"];

/// Specific compound words whose second morpheme starts with `ㅇ` + i/y-glide
/// and takes ㄴ-insertion (while the same second syllable in Sino-Korean words
/// like 만약, 금요일, 번역, 신용 does not).
const NIEUN_INSERT_COMPOUNDS: &[(&str, usize)] = &[
    ("알약", 1),
    ("물약", 1),
    ("내복약", 2),
    ("담요", 1),
    ("맨입", 1),
    ("앞일", 1),
    ("막일", 1),
    ("할일", 1),
    ("밭일", 1),
    ("식용유", 2),
    ("영업용", 2),
    ("콩엿", 1),
    ("서울역", 2),
    ("검열", 1),
];

/// Common Korean nominal postpositions (조사) that may attach directly after a
/// compound noun without changing its internal morpheme boundary.
const KNOWN_PARTICLES: &[&str] = &[
    "이",
    "가",
    "을",
    "를",
    "은",
    "는",
    "에",
    "에서",
    "에게",
    "의",
    "도",
    "만",
    "로",
    "으로",
    "와",
    "과",
    "까지",
    "부터",
    "처럼",
    "보다",
    "마저",
    "조차",
    "밖에",
    "이나",
    "나",
    "이라도",
    "이야",
    "야",
    "이다",
    "이에요",
    "예요",
    "이랑",
    "랑",
    "하고",
];

/// Sino-Korean bound suffixes starting with `ㄹ` that nasalize `ㄴ+ㄹ` to `[ㄴㄴ]`
/// instead of lateralizing to `[ㄹㄹ]` after a 2+ syllable stem ending in `ㄴ`
/// (표준 발음법 제20항 다만: 생산량 [생산냥], 의견란 [의견난], 결단력 [결단녁]…).
///
/// `령` is omitted because lexical place names like `대관령` lateralize
/// (`daegwallyeong`).
const NIEUN_RIEUL_NN_SUFFIXES: &[char] = &['량', '란', '력', '론', '료', '류', '례'];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Syllable {
    lead: u8,
    vowel: u8,
    tail: u8,
    /// Original precomposed Hangul character, kept for lexical rules such as
    /// `밟-` (where `ㄼ` simplifies to `ㅂ` instead of `ㄹ`).
    original: char,
}

impl Syllable {
    fn from_char(c: char) -> Option<Self> {
        let code = c as u32;
        if !(HANGUL_BASE..=HANGUL_END).contains(&code) {
            return None;
        }
        let offset = code - HANGUL_BASE;
        let lead = (offset / LEAD_STRIDE) as u8;
        let vowel = ((offset % LEAD_STRIDE) / TAIL_COUNT) as u8;
        let tail = (offset % TAIL_COUNT) as u8;
        Some(Self {
            lead,
            vowel,
            tail,
            original: c,
        })
    }
}

/// Romanizes a Korean string according to Revised Romanization.
///
/// Contiguous Hangul syllable runs are romanized with phonological assimilation;
/// spaces, punctuation, Latin text, and other scripts pass through unchanged.
pub fn romanize(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut run_start: Option<usize> = None;

    for (byte_idx, ch) in input.char_indices() {
        if is_hangul_syllable(ch) {
            if run_start.is_none() {
                run_start = Some(byte_idx);
            }
        } else {
            if let Some(start) = run_start.take() {
                out.push_str(&romanize_hangul_word(&input[start..byte_idx]));
            }
            out.push(ch);
        }
    }
    if let Some(start) = run_start {
        out.push_str(&romanize_hangul_word(&input[start..]));
    }
    out
}

/// Romanizes a lyrics line for Korean, returning `None` when the line contains
/// no Hangul syllables.
///
/// Produces no ruby spans; returns `text` and word-level UTF-16 `segments`.
pub fn romanize_line(line: &str) -> Option<LineReadingOut> {
    if !line.chars().any(is_hangul_syllable) {
        return None;
    }

    let mut out = String::with_capacity(line.len());
    let mut segments = Vec::new();
    let mut src_u16: u32 = 0;
    let mut read_u16: u32 = 0;

    let mut run_byte_start: Option<usize> = None;
    let mut run_src_u16_start: u32 = 0;

    for (byte_idx, ch) in line.char_indices() {
        let ch_u16 = ch.len_utf16() as u32;
        if is_hangul_syllable(ch) {
            if run_byte_start.is_none() {
                run_byte_start = Some(byte_idx);
                run_src_u16_start = src_u16;
            }
        } else {
            if let Some(start) = run_byte_start.take() {
                let rom = romanize_hangul_word(&line[start..byte_idx]);
                let rom_u16 = utf16_len(&rom);
                if rom_u16 > 0 {
                    segments.push(SegmentOut {
                        src_start: run_src_u16_start,
                        src_end: src_u16,
                        read_start: read_u16,
                        read_end: read_u16.saturating_add(rom_u16),
                    });
                }
                out.push_str(&rom);
                read_u16 = read_u16.saturating_add(rom_u16);
            }
            out.push(ch);
            read_u16 = read_u16.saturating_add(ch_u16);
        }
        src_u16 = src_u16.saturating_add(ch_u16);
    }

    if let Some(start) = run_byte_start {
        let rom = romanize_hangul_word(&line[start..]);
        let rom_u16 = utf16_len(&rom);
        if rom_u16 > 0 {
            segments.push(SegmentOut {
                src_start: run_src_u16_start,
                src_end: src_u16,
                read_start: read_u16,
                read_end: read_u16.saturating_add(rom_u16),
            });
        }
        out.push_str(&rom);
    }

    if out.trim().is_empty() {
        return None;
    }

    Some(LineReadingOut {
        ruby: Vec::new(),
        text: Some(out),
        segments,
    })
}

fn is_hangul_syllable(c: char) -> bool {
    (HANGUL_BASE..=HANGUL_END).contains(&(c as u32))
}

fn romanize_hangul_word(word: &str) -> String {
    let mut syls: Vec<Syllable> = word.chars().filter_map(Syllable::from_char).collect();
    if syls.is_empty() {
        return String::new();
    }

    let len = syls.len();

    // Stage 1: ㄴ-insertion (니은 첨가) at anchored compound/suffix boundaries.
    // Must run before palatalization so compounds like 밭일 [반닐] insert ㄴ
    // rather than palatalizing ㅌ+이 into ㅊ (which only applies to suffixes
    // like 같이 [가치]).
    apply_nieun_insertion(word, &mut syls);

    // Stage 2: Palatalization (구개음화) — ㄷ/ㅌ/ㄾ + 이, ㄷ + 히.
    for i in 0..len.saturating_sub(1) {
        let tail = syls[i].tail;
        let next_lead = syls[i + 1].lead;
        let next_vowel = syls[i + 1].vowel;
        if next_lead == L_IEUNG && next_vowel == V_I {
            match tail {
                T_D => {
                    syls[i].tail = T_NONE;
                    syls[i + 1].lead = L_J;
                }
                T_T => {
                    syls[i].tail = T_NONE;
                    syls[i + 1].lead = L_CH;
                }
                T_LT => {
                    syls[i].tail = T_L;
                    syls[i + 1].lead = L_CH;
                }
                _ => {}
            }
        } else if tail == T_D && next_lead == L_H && (next_vowel == V_I || next_vowel == V_YEO) {
            syls[i].tail = T_NONE;
            syls[i + 1].lead = L_CH;
        }
    }

    // Stage 3: ㅎ-aspiration, ㅎ-deletion, and stop + ㅎ merger (거센소리되기 / ㅎ 탈락).
    for i in 0..len.saturating_sub(1) {
        let tail = syls[i].tail;
        let next_lead = syls[i + 1].lead;

        // Batchim ㅎ / ㄶ / ㅀ before ㄱ/ㄷ/ㅈ/ㅅ/ㅇ/ㅎ
        if matches!(tail, T_H | T_NH | T_LH) {
            let residual_tail = match tail {
                T_H => T_NONE,
                T_NH => T_N,
                T_LH => T_L,
                _ => tail,
            };
            match next_lead {
                L_G => {
                    syls[i].tail = residual_tail;
                    syls[i + 1].lead = L_K;
                }
                L_D => {
                    syls[i].tail = residual_tail;
                    syls[i + 1].lead = L_T;
                }
                L_J => {
                    syls[i].tail = residual_tail;
                    syls[i + 1].lead = L_CH;
                }
                L_S | L_H => {
                    syls[i].tail = residual_tail;
                }
                L_IEUNG => {
                    // ㅎ drops before a vowel; the first consonant of ㄶ/ㅀ liaises.
                    syls[i].tail = T_NONE;
                    syls[i + 1].lead = match tail {
                        T_NH => L_N,
                        T_LH => L_R,
                        _ => L_IEUNG,
                    };
                }
                _ => {}
            }
            continue;
        }

        // Obstruent batchim + ㅎ -> aspirated initial consonant.
        if next_lead == L_H {
            match tail {
                T_G | T_KK | T_K | T_GS => {
                    syls[i].tail = T_NONE;
                    syls[i + 1].lead = L_K;
                }
                T_D | T_S | T_SS | T_T => {
                    syls[i].tail = T_NONE;
                    syls[i + 1].lead = L_T;
                }
                T_J | T_CH => {
                    syls[i].tail = T_NONE;
                    syls[i + 1].lead = L_CH;
                }
                T_B | T_P | T_BS => {
                    syls[i].tail = T_NONE;
                    syls[i + 1].lead = L_P;
                }
                T_LG => {
                    syls[i].tail = T_L;
                    syls[i + 1].lead = L_K;
                }
                T_LB | T_LP => {
                    syls[i].tail = T_L;
                    syls[i + 1].lead = L_P;
                }
                T_NJ => {
                    syls[i].tail = T_N;
                    syls[i + 1].lead = L_CH;
                }
                T_LT => {
                    syls[i].tail = T_L;
                    syls[i + 1].lead = L_T;
                }
                _ => {}
            }
        }
    }

    // Stage 4: Liaison (연음화) — non-ㅇ batchim rolls over to vowel-initial next syllable.
    for i in 0..len.saturating_sub(1) {
        if syls[i + 1].lead != L_IEUNG {
            continue;
        }
        let (new_tail, new_lead) = match syls[i].tail {
            T_NONE | T_NG => continue,
            T_G => (T_NONE, L_G),
            T_KK => (T_NONE, L_KK),
            T_N => (T_NONE, L_N),
            T_D => (T_NONE, L_D),
            T_L => (T_NONE, L_R),
            T_M => (T_NONE, L_M),
            T_B => (T_NONE, L_B),
            T_S => (T_NONE, L_S),
            T_SS => (T_NONE, L_SS),
            T_J => (T_NONE, L_J),
            T_CH => (T_NONE, L_CH),
            T_K => (T_NONE, L_K),
            T_T => (T_NONE, L_T),
            T_P => (T_NONE, L_P),
            // Double batchim: first stays in coda, second becomes onset.
            T_GS => (T_G, L_S),
            T_NJ => (T_N, L_J),
            T_LG => (T_L, L_G),
            T_LM => (T_L, L_M),
            T_LB => (T_L, L_B),
            T_LS => (T_L, L_S),
            T_LT => (T_L, L_T),
            T_LP => (T_L, L_P),
            T_BS => (T_B, L_S),
            // T_H / T_NH / T_LH already handled in Stage 3.
            _ => continue,
        };
        syls[i].tail = new_tail;
        syls[i + 1].lead = new_lead;
    }

    // Stage 5: Coda neutralization & consonant cluster simplification (받침의 발음).
    for i in 0..len {
        let next_lead = syls.get(i + 1).map(|s| s.lead);
        syls[i].tail = neutralize_tail(syls[i].tail, syls[i].original, next_lead);
    }

    // Stage 6: ㄹ-nasalization (ㄹ의 비음화) — ㄹ after ㄱ/ㄷ/ㅂ/ㅁ/ㅇ becomes ㄴ.
    for i in 0..len.saturating_sub(1) {
        if syls[i + 1].lead == L_R && matches!(syls[i].tail, T_G | T_D | T_B | T_M | T_NG) {
            syls[i + 1].lead = L_N;
        }
    }

    // Stage 7: Obstruent nasalization (장애음의 비음화) — ㄱ/ㄷ/ㅂ before ㄴ/ㅁ.
    for i in 0..len.saturating_sub(1) {
        if matches!(syls[i + 1].lead, L_N | L_M) {
            syls[i].tail = match syls[i].tail {
                T_G => T_NG,
                T_D => T_N,
                T_B => T_M,
                other => other,
            };
        }
    }

    // Stage 8a: ㄴ+ㄹ -> [ㄴㄴ] exceptions (표준 발음법 제20항 다만) before lateralization.
    apply_nieun_rieul_nn_exceptions(word, &mut syls);

    // Stage 8b: Lateralization (유음화) — ㄴ+ㄹ and ㄹ+ㄴ become ㄹ+ㄹ.
    for i in 0..len.saturating_sub(1) {
        match (syls[i].tail, syls[i + 1].lead) {
            (T_N, L_R) => {
                syls[i].tail = T_L;
                syls[i + 1].lead = L_R;
            }
            (T_L, L_N) => {
                syls[i + 1].lead = L_R;
            }
            _ => {}
        }
    }

    // Stage 9: Emit Revised Romanization strings.
    let mut out = String::with_capacity(len * 4);
    for i in 0..len {
        let s = syls[i];
        let prev_tail = if i > 0 { syls[i - 1].tail } else { T_NONE };
        let lead_str = if s.lead == L_R && prev_tail == T_L {
            // Consecutive ㄹ + ㄹ is always `ll` in Revised Romanization.
            "l"
        } else {
            LEAD_ROMAN[usize::from(s.lead)]
        };
        out.push_str(lead_str);
        out.push_str(VOWEL_ROMAN[usize::from(s.vowel)]);
        out.push_str(coda_roman(s.tail));
    }
    out
}

fn is_word_or_particle_boundary(after: &str) -> bool {
    let tail = after.strip_prefix('들').unwrap_or(after);
    tail.is_empty() || KNOWN_PARTICLES.contains(&tail)
}

fn apply_nieun_insertion(word: &str, syls: &mut [Syllable]) {
    let char_bytes: Vec<usize> = word.char_indices().map(|(idx, _)| idx).collect();
    if char_bytes.len() != syls.len() {
        return;
    }

    // Rule A: unambiguous compound second elements (잎, 여울, 여름, 연필, 이불…),
    // anchored to the end of the Hangul run (optionally followed by a known particle).
    for i in 1..syls.len() {
        let prev_tail = syls[i - 1].tail;
        if prev_tail == T_NONE || matches!(prev_tail, T_H | T_NH | T_LH) {
            continue;
        }
        if syls[i].lead != L_IEUNG {
            continue;
        }
        let rest = &word[char_bytes[i]..];
        if NIEUN_INSERT_SUFFIXES.iter().any(|suffix| {
            rest.strip_prefix(suffix)
                .is_some_and(is_word_or_particle_boundary)
        }) {
            syls[i].lead = L_N;
        }
    }

    // Rule B: known compound stems anchored to the start of the Hangul run
    // (optionally followed by a known particle).
    for &(compound, split_idx) in NIEUN_INSERT_COMPOUNDS {
        if let Some(after) = word.strip_prefix(compound) {
            if is_word_or_particle_boundary(after)
                && split_idx < syls.len()
                && syls[split_idx].lead == L_IEUNG
            {
                syls[split_idx].lead = L_N;
            }
        }
    }
}

fn apply_nieun_rieul_nn_exceptions(word: &str, syls: &mut [Syllable]) {
    let char_bytes: Vec<usize> = word.char_indices().map(|(idx, _)| idx).collect();
    if char_bytes.len() != syls.len() {
        return;
    }

    // Only apply after a 2+ syllable stem (i >= 2) so 2-syllable words like
    // 신라, 분량, 혼란, 언론 keep regular lateralization.
    for i in 2..syls.len() {
        if syls[i - 1].tail != T_N || syls[i].lead != L_R {
            continue;
        }
        if !NIEUN_RIEUL_NN_SUFFIXES.contains(&syls[i].original) {
            continue;
        }
        let after = if i + 1 < char_bytes.len() {
            &word[char_bytes[i + 1]..]
        } else {
            ""
        };
        if is_word_or_particle_boundary(after) {
            syls[i].lead = L_N;
        }
    }
}

fn neutralize_tail(tail: u8, original: char, next_lead: Option<u8>) -> u8 {
    match tail {
        T_NONE => T_NONE,
        T_G | T_KK | T_K | T_GS => T_G,
        T_N | T_NJ | T_NH => T_N,
        T_D | T_S | T_SS | T_J | T_CH | T_T | T_H => T_D,
        T_L | T_LS | T_LT | T_LH => T_L,
        T_LG => {
            // 표준 발음법 제11항 다만: ㄺ before ㄱ simplifies to ㄹ (읽고 -> ilgo).
            if next_lead == Some(L_G) {
                T_L
            } else {
                T_G
            }
        }
        T_LM => T_M,
        T_LB => {
            // 표준 발음법 제10항 다만: `밟-` simplifies to ㅂ before a consonant.
            if original == '밟' {
                T_B
            } else {
                T_L
            }
        }
        T_LP | T_B | T_P | T_BS => T_B,
        T_M => T_M,
        T_NG => T_NG,
        _ => T_NONE,
    }
}

fn coda_roman(tail: u8) -> &'static str {
    match tail {
        T_G => "k",
        T_N => "n",
        T_D => "t",
        T_L => "l",
        T_M => "m",
        T_B => "p",
        T_NG => "ng",
        _ => "",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn non_hangul_line_returns_none() {
        assert!(romanize_line("").is_none());
        assert!(romanize_line("   ").is_none());
        assert!(romanize_line("Oh baby, I love you! 123").is_none());
        assert!(romanize_line("夜空の星").is_none());
    }

    #[test]
    fn segments_use_utf16_offsets_with_emoji_and_mixed_text() {
        // 🎵 is 2 UTF-16 code units, space is 1 -> "보고" starts at UTF-16 offset 3.
        let line = "🎵 보고 싶다!";
        let reading = romanize_line(line).expect("has hangul");
        assert!(reading.ruby.is_empty());
        assert_eq!(reading.text.as_deref(), Some("🎵 bogo sipda!"));
        assert_eq!(
            reading.segments,
            vec![
                SegmentOut {
                    src_start: 3,
                    src_end: 5,
                    read_start: 3,
                    read_end: 7,
                },
                SegmentOut {
                    src_start: 6,
                    src_end: 8,
                    read_start: 8,
                    read_end: 13,
                },
            ]
        );
    }

    #[test]
    fn sino_korean_y_glide_words_do_not_over_insert_nieun() {
        let cases = [
            ("인연", "inyeon"),
            ("환영", "hwanyeong"),
            ("공연", "gongyeon"),
            ("만약", "manyak"),
            ("신용", "sinyong"),
            ("금요일", "geumyoil"),
            ("일요일", "iryoil"),
            ("월요일", "woryoil"),
            ("목요일", "mogyoil"),
            ("번역", "beonyeok"),
        ];
        for (src, want) in cases {
            assert_eq!(romanize(src), want, "input: {src}");
        }
    }

    #[test]
    fn nieun_insertion_respects_boundaries_and_precedes_palatalization() {
        let cases = [
            // Compound 밭+일 inserts ㄴ before ㅌ+이 palatalization (표준 발음법 제29항: 밭일 [반닐]).
            ("밭일", "bannil"),
            ("밭일을", "bannireul"),
            // Suffix -이 still palatalizes ㅌ+이 -> ㅊ (표준 발음법 제17항: 같이 [가치]).
            ("같이", "gachi"),
            // Anchored suffixes still trigger before known particles.
            ("꽃잎이", "kkonnipi"),
            // Suffix 요기 must not match mid-word inside 필요기간 (필요 [피료] -> piryo).
            ("필요기간", "piryogigan"),
            // Compound 막일 must not match as a prefix of unspaced 막+일어나
            // (liaison under 표준 발음법 제13/15항 & RR -> [마기러나] magireona).
            ("막일", "mangnil"),
            ("막일어나", "magireona"),
        ];
        for (src, want) in cases {
            assert_eq!(romanize(src), want, "input: {src}");
        }
    }

    #[test]
    fn nieun_rieul_nn_exceptions_preserve_regular_lateralization() {
        let cases = [
            // 표준 발음법 제20항 다만: 2+ syllable stem ending in ㄴ + Sino-Korean ㄹ suffix -> nn.
            ("생산량", "saengsannyang"),
            ("의견란", "uigyeonnan"),
            ("의견란에", "uigyeonnane"),
            ("결단력", "gyeoldannyeok"),
            ("이원론", "iwonnon"),
            // Regular lateralization stays ll.
            ("신라", "silla"),
            ("별내", "byeollae"),
            ("분량", "bullyang"),
            ("혼란", "hollan"),
            ("대관령", "daegwallyeong"),
        ];
        for (src, want) in cases {
            assert_eq!(romanize(src), want, "input: {src}");
        }
    }
}
