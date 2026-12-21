//! Modified Hepburn kana-to-romaji converter.
//!
//! Covers hiragana, katakana, extended katakana loanword digraphs (フェ, ティー,
//! ヴァ, ディ, ドゥ, フォ…), halfwidth katakana (including `ﾞ`/`ﾟ`), sokuon
//! (`っ`/`ッ`, including across token boundaries via [`kana_phrase_to_romaji`]),
//! chōonpu (`ー`/`ｰ`), kana iteration marks (`ゝ`/`ゞ`/`ヽ`/`ヾ`), and particle
//! overrides (`は` → `wa`, `へ` → `e`) when marked by the caller. Kanji and the
//! kanji iteration mark `々` are preserved verbatim without reading them.

/// A piece of kana text passed to [`kana_phrase_to_romaji`], with an optional
/// particle marker from a morphological analyzer (e.g. `助詞` in lindera).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct KanaToken<'a> {
    pub text: &'a str,
    pub is_particle: bool,
}

impl<'a> KanaToken<'a> {
    pub const fn word(text: &'a str) -> Self {
        Self {
            text,
            is_particle: false,
        }
    }

    pub const fn particle(text: &'a str) -> Self {
        Self {
            text,
            is_particle: true,
        }
    }
}

/// Converts a single kana string to Modified Hepburn romaji.
///
/// Non-kana characters (ASCII, kanji, `々`, punctuation, whitespace) pass
/// through unchanged.
pub fn kana_to_romaji(input: &str) -> String {
    kana_phrase_to_romaji(&[KanaToken::word(input)])
}

/// Converts a single token to Modified Hepburn romaji, applying the particle
/// readings (`は` → `wa`, `へ` → `e`) when `is_particle` is true.
pub fn kana_token_to_romaji(input: &str, is_particle: bool) -> String {
    kana_phrase_to_romaji(&[KanaToken {
        text: input,
        is_particle,
    }])
}

/// Converts a contiguous sequence of tokens to Modified Hepburn romaji as one
/// phrase.
///
/// Keeping phrase context across tokens allows:
/// - a trailing `っ`/`ッ` on one token to geminate the initial consonant of the
///   following token (e.g. `ちかっ` + `た` → `chikatta`),
/// - a trailing `ん`/`ン` before a vowel or `y` in the next token to insert `'`,
/// - a leading `ー` on a token to lengthen the preceding token's final vowel,
/// - a leading kana iteration mark (`ゝ`/`ゞ`/`ヽ`/`ヾ`) on a token to repeat
///   the preceding token's final kana,
/// - particle tokens `は`/`へ` to render as `wa`/`e` without affecting non-
///   particle occurrences.
pub fn kana_phrase_to_romaji(tokens: &[KanaToken<'_>]) -> String {
    aligned_romaji(tokens).0
}

/// Return each token's UTF-16 end after resolving deferred ん and っ.
/// None joins adjacent tokens whose boundary splits a single sound.
pub(crate) fn aligned_romaji(tokens: &[KanaToken<'_>]) -> (String, Vec<Option<u32>>) {
    let mut ends = Vec::with_capacity(tokens.len());
    // Normalize every token into canonical katakana (expanding halfwidth kana,
    // combining dakuten/handakuten, and kana iteration marks) while applying
    // particle overrides per token before joining into one stream.
    let mut stream: Vec<char> = Vec::new();
    for (i, token) in tokens.iter().enumerate() {
        let prev_kana = stream.last().copied();
        // Compose a leading mark with the preceding token before resolving
        // iteration marks and digraphs. Suppress the now-internal boundary.
        let mut chars = token.text.chars();
        let composed = match chars.next() {
            Some('\u{3099}' | 'ﾞ') => prev_kana.and_then(add_dakuten),
            Some('\u{309a}' | 'ﾟ') => prev_kana.and_then(add_handakuten),
            _ => None,
        };
        let input = if let (Some(kana), Some(last), Some(end)) =
            (composed, stream.last_mut(), ends.last_mut())
        {
            *last = kana;
            *end = None;
            chars.as_str()
        } else {
            token.text
        };
        let mut norm = normalize_kana(input, stream.last().copied());
        // A detached voicing mark makes は or へ part of another syllable.
        if token.is_particle
            && norm.len() == 1
            && !tokens
                .get(i + 1)
                .is_some_and(|next| next.text.starts_with(['\u{3099}', '\u{309a}', 'ﾞ', 'ﾟ']))
        {
            match norm[0] {
                'ハ' => norm[0] = 'ワ',
                'ヘ' => norm[0] = 'エ',
                _ => {}
            }
        }
        stream.extend(norm);
        ends.push(Some(stream.len()));
    }

    let mut offsets = Vec::with_capacity(tokens.len());
    let mut bytes = 0;
    let mut units = 0;
    let text = convert_normalized_stream(&stream, |index, out| {
        while let Some(&end) = ends.get(offsets.len()) {
            if end.is_some_and(|i| i > index) {
                break;
            }
            if end != Some(index) {
                offsets.push(None);
                continue;
            }
            units += crate::utf16::utf16_len(&out[bytes..]);
            bytes = out.len();
            offsets.push(Some(units));
        }
    });
    (text, offsets)
}

/// Normalizes halfwidth katakana (with `ﾞ`/`ﾟ`), combining dakuten/handakuten,
/// hiragana → katakana, and kana iteration marks (`ゝ`/`ゞ`/`ヽ`/`ヾ`).
/// `prev_kana` supplies the previous token's trailing normalized character so
/// iteration marks at the start of a token still expand across token splits.
/// Non-kana characters (including `々`) are preserved untouched.
fn normalize_kana(input: &str, prev_kana: Option<char>) -> Vec<char> {
    // Pass 1: halfwidth katakana + combining dakuten/handakuten -> fullwidth.
    let raw: Vec<char> = input.chars().collect();
    let mut full: Vec<char> = Vec::with_capacity(raw.len());
    let mut i = 0;
    while i < raw.len() {
        let ch = raw[i];
        let next = raw.get(i + 1).copied();

        if let Some(base) = halfwidth_to_katakana(ch) {
            if matches!(next, Some('ﾞ' | '\u{3099}')) {
                if let Some(voiced) = add_dakuten(base) {
                    full.push(voiced);
                    i += 2;
                    continue;
                }
            } else if matches!(next, Some('ﾟ' | '\u{309A}')) {
                if let Some(semi) = add_handakuten(base) {
                    full.push(semi);
                    i += 2;
                    continue;
                }
            }
            full.push(base);
            i += 1;
            continue;
        }

        // Convert fullwidth hiragana (U+3041..=U+3096) to katakana so the
        // downstream digraph table handles both scripts uniformly.
        let canonical = hiragana_to_katakana(ch);
        if matches!(next, Some('\u{3099}')) {
            if let Some(voiced) = add_dakuten(canonical) {
                full.push(voiced);
                i += 2;
                continue;
            }
        } else if matches!(next, Some('\u{309A}')) {
            if let Some(semi) = add_handakuten(canonical) {
                full.push(semi);
                i += 2;
                continue;
            }
        }

        full.push(canonical);
        i += 1;
    }

    // Pass 2: expand kana iteration marks `ゝ`/`ゞ`/`ヽ`/`ヾ`.
    // Kanji iteration mark `々` is intentionally NOT touched.
    let mut out: Vec<char> = Vec::with_capacity(full.len());
    for ch in full {
        match ch {
            'ゝ' | 'ヽ' => {
                if let Some(prev) = out
                    .last()
                    .copied()
                    .or(prev_kana)
                    .filter(|&c| is_repeatable_kana(c))
                {
                    out.push(remove_dakuten(prev));
                } else {
                    out.push(ch);
                }
            }
            'ゞ' | 'ヾ' => {
                if let Some(prev) = out
                    .last()
                    .copied()
                    .or(prev_kana)
                    .filter(|&c| is_repeatable_kana(c))
                {
                    let base = remove_dakuten(prev);
                    out.push(add_dakuten(base).unwrap_or(prev));
                } else {
                    out.push(ch);
                }
            }
            _ => out.push(ch),
        }
    }
    out
}

fn convert_normalized_stream(chars: &[char], mut boundary: impl FnMut(usize, &str)) -> String {
    let mut out = String::new();
    let mut pending_sokuon = false;
    let mut pending_n = false;
    let mut i = 0;

    while i < chars.len() {
        let ch = chars[i];

        // Sokuon: defer consonant doubling until we read the next mora.
        if ch == 'ッ' {
            if pending_n {
                out.push('n');
                pending_n = false;
            }
            boundary(i, &out);
            pending_sokuon = true;
            i += 1;
            continue;
        }

        // Syllabic N: defer emitting `n` vs `n'` until we see what follows.
        if ch == 'ン' {
            if pending_n {
                out.push('n');
            }
            // A sokuon immediately before `ん` is non-standard; drop pending_sokuon.
            pending_sokuon = false;
            boundary(i, &out);
            pending_n = true;
            i += 1;
            continue;
        }

        // Long vowel mark: repeat the immediately preceding ASCII vowel.
        if ch == 'ー' {
            if pending_n {
                out.push('n');
                pending_n = false;
            }
            pending_sokuon = false;
            boundary(i, &out);
            if let Some(v) = last_ascii_vowel(&out) {
                out.push(v);
            } else {
                out.push('-');
            }
            i += 1;
            continue;
        }

        // Counter/linking `ヶ` between digits or kanji (e.g. 三ヶ月, 3ヶ月,
        // 三ヶ所) is read `ka` rather than `ke`.
        let matched = if ch == 'ヶ'
            && i > 0
            && is_digit_or_kanji(chars[i - 1])
            && chars.get(i + 1).copied().is_some_and(is_digit_or_kanji)
        {
            Some(("ka", 1usize))
        } else {
            (if i + 1 < chars.len() {
                lookup_digraph(ch, chars[i + 1]).map(|rom| (rom, 2usize))
            } else {
                None
            })
            .or_else(|| lookup_single(ch).map(|rom| (rom, 1usize)))
        };

        if let Some((rom, step)) = matched {
            if pending_n {
                out.push('n');
                if starts_with_vowel_or_y(rom) {
                    out.push('\'');
                }
                pending_n = false;
            }
            if pending_sokuon {
                emit_sokuon_prefix(&mut out, rom);
                pending_sokuon = false;
            }
            boundary(i, &out);
            out.push_str(rom);
            i += step;
        } else {
            // Non-kana character (ASCII, kanji, `々`, space, punctuation).
            if pending_n {
                out.push('n');
                pending_n = false;
            }
            pending_sokuon = false;
            boundary(i, &out);
            out.push(ch);
            i += 1;
        }
    }

    if pending_n {
        out.push('n');
    }
    // Trailing `っ`/`ッ` with no following consonant is dropped (glottal stop).
    boundary(chars.len(), &out);

    out
}

fn emit_sokuon_prefix(out: &mut String, next_romaji: &str) {
    if next_romaji.starts_with("ch") {
        // Modified Hepburn: `っ` before `ch` writes `t` (e.g. まっちゃ -> matcha).
        out.push('t');
    } else if let Some(first) = next_romaji.chars().next() {
        if first.is_ascii_alphabetic() && !is_ascii_vowel(first) {
            out.push(first);
        }
    }
}

fn is_ascii_vowel(c: char) -> bool {
    matches!(c, 'a' | 'e' | 'i' | 'o' | 'u')
}

fn starts_with_vowel_or_y(rom: &str) -> bool {
    rom.chars()
        .next()
        .is_some_and(|c| is_ascii_vowel(c) || c == 'y')
}

fn last_ascii_vowel(s: &str) -> Option<char> {
    let last = s.chars().last()?;
    is_ascii_vowel(last).then_some(last)
}

fn hiragana_to_katakana(c: char) -> char {
    let code = c as u32;
    if (0x3041..=0x3096).contains(&code) {
        char::from_u32(code + 0x60).unwrap_or(c)
    } else {
        c
    }
}

fn is_repeatable_kana(c: char) -> bool {
    let code = c as u32;
    (0x30A1..=0x30FA).contains(&code) && !matches!(c, 'ッ' | 'ン' | 'ー')
}

fn is_digit_or_kanji(c: char) -> bool {
    if c.is_ascii_digit() {
        return true;
    }
    let code = c as u32;
    matches!(
        code,
        0xFF10..=0xFF19 // Fullwidth digits ０..９
        | 0x3007 // Ideographic number zero 〇
        | 0x3400..=0x4DBF // CJK Unified Ideographs Extension A
        | 0x4E00..=0x9FFF // CJK Unified Ideographs
        | 0xF900..=0xFAFF // CJK Compatibility Ideographs
        | 0x20000..=0x323AF // CJK Unified Ideographs Extensions B–I
    )
}

fn halfwidth_to_katakana(c: char) -> Option<char> {
    let out = match c {
        'ｦ' => 'ヲ',
        'ｧ' => 'ァ',
        'ｨ' => 'ィ',
        'ｩ' => 'ゥ',
        'ｪ' => 'ェ',
        'ｫ' => 'ォ',
        'ｬ' => 'ャ',
        'ｭ' => 'ュ',
        'ｮ' => 'ョ',
        'ｯ' => 'ッ',
        'ｰ' => 'ー',
        'ｱ' => 'ア',
        'ｲ' => 'イ',
        'ｳ' => 'ウ',
        'ｴ' => 'エ',
        'ｵ' => 'オ',
        'ｶ' => 'カ',
        'ｷ' => 'キ',
        'ｸ' => 'ク',
        'ｹ' => 'ケ',
        'ｺ' => 'コ',
        'ｻ' => 'サ',
        'ｼ' => 'シ',
        'ｽ' => 'ス',
        'ｾ' => 'セ',
        'ｿ' => 'ソ',
        'ﾀ' => 'タ',
        'ﾁ' => 'チ',
        'ﾂ' => 'ツ',
        'ﾃ' => 'テ',
        'ﾄ' => 'ト',
        'ﾅ' => 'ナ',
        'ﾆ' => 'ニ',
        'ﾇ' => 'ヌ',
        'ﾈ' => 'ネ',
        'ﾉ' => 'ノ',
        'ﾊ' => 'ハ',
        'ﾋ' => 'ヒ',
        'ﾌ' => 'フ',
        'ﾍ' => 'ヘ',
        'ﾎ' => 'ホ',
        'ﾏ' => 'マ',
        'ﾐ' => 'ミ',
        'ﾑ' => 'ム',
        'ﾒ' => 'メ',
        'ﾓ' => 'モ',
        'ﾔ' => 'ヤ',
        'ﾕ' => 'ユ',
        'ﾖ' => 'ヨ',
        'ﾗ' => 'ラ',
        'ﾘ' => 'リ',
        'ﾙ' => 'ル',
        'ﾚ' => 'レ',
        'ﾛ' => 'ロ',
        'ﾜ' => 'ワ',
        'ﾝ' => 'ン',
        _ => return None,
    };
    Some(out)
}

fn add_dakuten(c: char) -> Option<char> {
    let out = match c {
        'ウ' => 'ヴ',
        'カ' => 'ガ',
        'キ' => 'ギ',
        'ク' => 'グ',
        'ケ' => 'ゲ',
        'コ' => 'ゴ',
        'サ' => 'ザ',
        'シ' => 'ジ',
        'ス' => 'ズ',
        'セ' => 'ゼ',
        'ソ' => 'ゾ',
        'タ' => 'ダ',
        'チ' => 'ヂ',
        'ツ' => 'ヅ',
        'テ' => 'デ',
        'ト' => 'ド',
        'ハ' => 'バ',
        'ヒ' => 'ビ',
        'フ' => 'ブ',
        'ヘ' => 'ベ',
        'ホ' => 'ボ',
        'ワ' => 'ヷ',
        'ヰ' => 'ヸ',
        'ヱ' => 'ヹ',
        'ヲ' => 'ヺ',
        _ => return None,
    };
    Some(out)
}

fn add_handakuten(c: char) -> Option<char> {
    let out = match c {
        'ハ' => 'パ',
        'ヒ' => 'ピ',
        'フ' => 'プ',
        'ヘ' => 'ペ',
        'ホ' => 'ポ',
        _ => return None,
    };
    Some(out)
}

fn remove_dakuten(c: char) -> char {
    match c {
        'ヴ' => 'ウ',
        'ガ' => 'カ',
        'ギ' => 'キ',
        'グ' => 'ク',
        'ゲ' => 'ケ',
        'ゴ' => 'コ',
        'ザ' => 'サ',
        'ジ' => 'シ',
        'ズ' => 'ス',
        'ゼ' => 'セ',
        'ゾ' => 'ソ',
        'ダ' => 'タ',
        'ヂ' => 'チ',
        'ヅ' => 'ツ',
        'デ' => 'テ',
        'ド' => 'ト',
        'バ' | 'パ' => 'ハ',
        'ビ' | 'ピ' => 'ヒ',
        'ブ' | 'プ' => 'フ',
        'ベ' | 'ペ' => 'ヘ',
        'ボ' | 'ポ' => 'ホ',
        'ヷ' => 'ワ',
        'ヸ' => 'ヰ',
        'ヹ' => 'ヱ',
        'ヺ' => 'ヲ',
        _ => c,
    }
}

fn lookup_digraph(a: char, b: char) -> Option<&'static str> {
    let out = match (a, b) {
        // Standard yōon
        ('キ', 'ャ') => "kya",
        ('キ', 'ュ') => "kyu",
        ('キ', 'ョ') => "kyo",
        ('キ', 'ェ') => "kye",
        ('ギ', 'ャ') => "gya",
        ('ギ', 'ュ') => "gyu",
        ('ギ', 'ョ') => "gyo",
        ('ギ', 'ェ') => "gye",
        ('シ', 'ャ') => "sha",
        ('シ', 'ュ') => "shu",
        ('シ', 'ョ') => "sho",
        ('シ', 'ェ') => "she",
        ('ジ', 'ャ') | ('ヂ', 'ャ') => "ja",
        ('ジ', 'ュ') | ('ヂ', 'ュ') => "ju",
        ('ジ', 'ョ') | ('ヂ', 'ョ') => "jo",
        ('ジ', 'ェ') | ('ヂ', 'ェ') => "je",
        ('チ', 'ャ') => "cha",
        ('チ', 'ュ') => "chu",
        ('チ', 'ョ') => "cho",
        ('チ', 'ェ') => "che",
        ('ニ', 'ャ') => "nya",
        ('ニ', 'ュ') => "nyu",
        ('ニ', 'ョ') => "nyo",
        ('ニ', 'ェ') => "nye",
        ('ヒ', 'ャ') => "hya",
        ('ヒ', 'ュ') => "hyu",
        ('ヒ', 'ョ') => "hyo",
        ('ヒ', 'ェ') => "hye",
        ('ビ', 'ャ') => "bya",
        ('ビ', 'ュ') => "byu",
        ('ビ', 'ョ') => "byo",
        ('ビ', 'ェ') => "bye",
        ('ピ', 'ャ') => "pya",
        ('ピ', 'ュ') => "pyu",
        ('ピ', 'ョ') => "pyo",
        ('ピ', 'ェ') => "pye",
        ('ミ', 'ャ') => "mya",
        ('ミ', 'ュ') => "myu",
        ('ミ', 'ョ') => "myo",
        ('ミ', 'ェ') => "mye",
        ('リ', 'ャ') => "rya",
        ('リ', 'ュ') => "ryu",
        ('リ', 'ョ') => "ryo",
        ('リ', 'ェ') => "rye",

        // Extended katakana: F-row
        ('フ', 'ァ') => "fa",
        ('フ', 'ィ') => "fi",
        ('フ', 'ェ') => "fe",
        ('フ', 'ォ') => "fo",
        ('フ', 'ャ') => "fya",
        ('フ', 'ュ') => "fyu",
        ('フ', 'ョ') => "fyo",

        // Extended katakana: V-row
        ('ヴ', 'ァ') => "va",
        ('ヴ', 'ィ') => "vi",
        ('ヴ', 'ェ') => "ve",
        ('ヴ', 'ォ') => "vo",
        ('ヴ', 'ャ') => "vya",
        ('ヴ', 'ュ') => "vyu",
        ('ヴ', 'ョ') => "vyo",

        // Extended katakana: T-row & D-row
        ('テ', 'ィ') => "ti",
        ('テ', 'ャ') => "tya",
        ('テ', 'ュ') => "tyu",
        ('テ', 'ョ') => "tyo",
        ('ト', 'ゥ') => "tu",
        ('デ', 'ィ') => "di",
        ('デ', 'ャ') => "dya",
        ('デ', 'ュ') => "dyu",
        ('デ', 'ョ') => "dyo",
        ('ド', 'ゥ') => "du",

        // Extended katakana: W-row & Y-row
        ('ウ', 'ァ') => "wa",
        ('ウ', 'ィ') => "wi",
        ('ウ', 'ェ') => "we",
        ('ウ', 'ォ') => "wo",
        ('イ', 'ェ') => "ye",

        // Extended katakana: TS-row
        ('ツ', 'ァ') => "tsa",
        ('ツ', 'ィ') => "tsi",
        ('ツ', 'ェ') => "tse",
        ('ツ', 'ォ') => "tso",
        ('ツ', 'ュ') => "tsyu",

        // Extended katakana: S/Z + small i
        ('ス', 'ィ') => "si",
        ('ズ', 'ィ') => "zi",

        // Extended katakana: KW/GW-row
        ('ク', 'ァ') => "kwa",
        ('ク', 'ィ') => "kwi",
        ('ク', 'ェ') => "kwe",
        ('ク', 'ォ') => "kwo",
        ('グ', 'ァ') => "gwa",
        ('グ', 'ィ') => "gwi",
        ('グ', 'ェ') => "gwe",
        ('グ', 'ォ') => "gwo",

        // Rare foreign H-row
        ('ホ', 'ゥ') => "hu",

        _ => return None,
    };
    Some(out)
}

fn lookup_single(c: char) -> Option<&'static str> {
    let out = match c {
        'ア' | 'ァ' => "a",
        'イ' | 'ィ' => "i",
        'ウ' | 'ゥ' => "u",
        'エ' | 'ェ' => "e",
        'オ' | 'ォ' => "o",

        'カ' | 'ヵ' => "ka",
        'キ' => "ki",
        'ク' => "ku",
        'ケ' | 'ヶ' => "ke",
        'コ' => "ko",

        'ガ' => "ga",
        'ギ' => "gi",
        'グ' => "gu",
        'ゲ' => "ge",
        'ゴ' => "go",

        'サ' => "sa",
        'シ' => "shi",
        'ス' => "su",
        'セ' => "se",
        'ソ' => "so",

        'ザ' => "za",
        'ジ' => "ji",
        'ズ' => "zu",
        'ゼ' => "ze",
        'ゾ' => "zo",

        'タ' => "ta",
        'チ' => "chi",
        'ツ' => "tsu",
        'テ' => "te",
        'ト' => "to",

        'ダ' => "da",
        'ヂ' => "ji",
        'ヅ' => "zu",
        'デ' => "de",
        'ド' => "do",

        'ナ' => "na",
        'ニ' => "ni",
        'ヌ' => "nu",
        'ネ' => "ne",
        'ノ' => "no",

        'ハ' => "ha",
        'ヒ' => "hi",
        'フ' => "fu",
        'ヘ' => "he",
        'ホ' => "ho",

        'バ' => "ba",
        'ビ' => "bi",
        'ブ' => "bu",
        'ベ' => "be",
        'ボ' => "bo",

        'パ' => "pa",
        'ピ' => "pi",
        'プ' => "pu",
        'ペ' => "pe",
        'ポ' => "po",

        'マ' => "ma",
        'ミ' => "mi",
        'ム' => "mu",
        'メ' => "me",
        'モ' => "mo",

        'ヤ' | 'ャ' => "ya",
        'ユ' | 'ュ' => "yu",
        'ヨ' | 'ョ' => "yo",

        'ラ' => "ra",
        'リ' => "ri",
        'ル' => "ru",
        'レ' => "re",
        'ロ' => "ro",

        'ワ' | 'ヮ' => "wa",
        'ヰ' => "i",
        'ヱ' => "e",
        'ヲ' => "o",

        'ヴ' => "vu",
        'ヷ' => "va",
        'ヸ' => "vi",
        'ヹ' => "ve",
        'ヺ' => "vo",

        _ => return None,
    };
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn basic_hepburn_hiragana_and_katakana() {
        let cases = [
            ("あいうえお", "aiueo"),
            ("さしすせそ", "sashisuseso"),
            ("たちつてと", "tachitsuteto"),
            ("はひふへほ", "hahifuheho"),
            ("ざじずぜぞ", "zajizuzezo"),
            ("だぢづでど", "dajizudedo"),
            ("しゃしゅしょ", "shashusho"),
            ("ちゃちゅちょ", "chachucho"),
            ("じゃじゅじょ", "jajujo"),
            ("しんあい", "shin'ai"),
            ("こんや", "kon'ya"),
            ("しんぶん", "shinbun"),
            ("あいを", "aio"),
            ("カタカナ", "katakana"),
        ];
        for (src, want) in cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }
    }

    #[test]
    fn extended_katakana_loanwords() {
        let cases = [
            ("カフェ", "kafe"),
            ("パーティー", "paatii"),
            ("ヴァイオリン", "vaiorin"),
            ("ディズニー", "dizunii"),
            ("ドゥー", "duu"),
            ("フォーク", "fooku"),
            ("ウィンドウ", "windou"),
            ("ウェディング", "wedingu"),
            ("ウォーター", "wootaa"),
            ("シェイク", "sheiku"),
            ("ジェット", "jetto"),
            ("チェリー", "cherii"),
            ("ツァー", "tsaa"),
            ("デュエット", "dyuetto"),
            ("クォーツ", "kwootsu"),
            ("ヴィーナス", "viinasu"),
            ("ヴェール", "veeru"),
            ("ヴォーカル", "vookaru"),
            ("ふぇ", "fe"),
            ("ゔぁ", "va"),
        ];
        for (src, want) in cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }
    }

    #[test]
    fn sokuon_within_words_and_across_token_boundaries() {
        let single_cases = [
            ("きって", "kitte"),
            ("がっこう", "gakkou"),
            ("ざっし", "zasshi"),
            ("まっちゃ", "matcha"),
            ("こっち", "kotchi"),
            ("ベッド", "beddo"),
            ("バッグ", "baggu"),
            ("スタッフ", "sutaffu"),
            ("キャッチ", "kyatchi"),
            ("あっ！", "a！"),
        ];
        for (src, want) in single_cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }

        // Cross-token sokuon (as produced when a morphological analyzer splits
        // stem + auxiliary, e.g. 誓っ + た).
        let phrase_cases: &[(&[KanaToken<'_>], &str)] = &[
            (
                &[KanaToken::word("ちかっ"), KanaToken::word("た")],
                "chikatta",
            ),
            (&[KanaToken::word("まっ"), KanaToken::word("て")], "matte"),
            (
                &[KanaToken::word("いっ"), KanaToken::word("ちゃった")],
                "itchatta",
            ),
            (&[KanaToken::word("きっ"), KanaToken::word("ぷ")], "kippu"),
            (
                &[KanaToken::word("かッ"), KanaToken::word("こいい")],
                "kakkoii",
            ),
        ];
        for (tokens, want) in phrase_cases {
            assert_eq!(kana_phrase_to_romaji(tokens), *want);
        }
    }

    #[test]
    fn long_vowel_mark_choonpu() {
        let cases = [
            ("ラーメン", "raamen"),
            ("ティー", "tii"),
            ("スーパー", "suupaa"),
            ("ケーキ", "keeki"),
            ("コーヒー", "koohii"),
            ("さよーならー", "sayoonaraa"),
            ("あーー", "aaa"),
            ("ユーザー", "yuuzaa"),
        ];
        for (src, want) in cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }

        // Leading chōonpu across token boundary lengthens previous token's vowel.
        let across = kana_phrase_to_romaji(&[KanaToken::word("ティ"), KanaToken::word("ー")]);
        assert_eq!(across, "tii");
    }

    #[test]
    fn halfwidth_katakana_with_voicing_and_digraphs() {
        let cases = [
            ("ｶﾀｶﾅ", "katakana"),
            ("ｶﾞｷﾞｸﾞｹﾞｺﾞ", "gagigugego"),
            ("ﾊﾟﾋﾟﾌﾟﾍﾟﾎﾟ", "papipupepo"),
            ("ｶﾌｪ", "kafe"),
            ("ﾃｨｰ", "tii"),
            ("ｳﾞｧｲｵﾘﾝ", "vaiorin"),
            ("ﾊﾞｯｸﾞ", "baggu"),
            ("ｽｰﾊﾟｰ", "suupaa"),
        ];
        for (src, want) in cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }
    }

    #[test]
    fn kana_iteration_marks() {
        let cases = [
            ("こゝろ", "kokoro"),
            ("あゝ", "aa"),
            ("いすゞ", "isuzu"),
            ("つゞく", "tsuzuku"),
            ("たゞ", "tada"),
            ("ばゞ", "baba"),
            ("ばゝ", "baha"),
            ("チヽ", "chichi"),
            ("ハヾ", "haba"),
            ("バヾ", "baba"),
            ("ゝあ", "ゝa"),
        ];
        for (src, want) in cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }

        // Cross-token kana iteration marks inherit the preceding token's last kana.
        let cross_token_cases: &[(&[KanaToken<'_>], &str)] = &[
            (&[KanaToken::word("こ"), KanaToken::word("ゝろ")], "kokoro"),
            (&[KanaToken::word("いす"), KanaToken::word("ゞ")], "isuzu"),
            (&[KanaToken::word("ば"), KanaToken::word("ゝ")], "baha"),
            (&[KanaToken::word("ハ"), KanaToken::word("ヾ")], "haba"),
            (&[KanaToken::word("チ"), KanaToken::word("ヽ")], "chichi"),
            (
                &[
                    KanaToken::word("いす"),
                    KanaToken::word(" "),
                    KanaToken::word("ゞ"),
                ],
                "isu ゞ",
            ),
            (&[KanaToken::word("ゝ"), KanaToken::word("あ")], "ゝa"),
        ];
        for (tokens, want) in cross_token_cases {
            assert_eq!(kana_phrase_to_romaji(tokens), *want);
        }
    }

    #[test]
    fn kanji_iteration_mark_is_preserved_not_read() {
        let cases = [
            ("人々", "人々"),
            ("時々", "時々"),
            ("日々", "日々"),
            ("きみと日々", "kimito日々"),
            ("様々なおもい", "様々naomoi"),
            ("々", "々"),
        ];
        for (src, want) in cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }
    }

    #[test]
    fn particle_ha_and_he_override_only_when_marked() {
        assert_eq!(
            kana_phrase_to_romaji(&[KanaToken::particle("は"), KanaToken::word("\u{3099}")]),
            "ba"
        );
        // Marked as particles: は -> wa, へ -> e
        assert_eq!(kana_token_to_romaji("は", true), "wa");
        assert_eq!(kana_token_to_romaji("へ", true), "e");
        assert_eq!(kana_token_to_romaji("ハ", true), "wa");
        assert_eq!(kana_token_to_romaji("ヘ", true), "e");
        assert_eq!(kana_token_to_romaji("ﾊ", true), "wa");
        assert_eq!(kana_token_to_romaji("ﾍ", true), "e");

        // Not marked as particles: keep ha / he
        assert_eq!(kana_token_to_romaji("は", false), "ha");
        assert_eq!(kana_token_to_romaji("へ", false), "he");
        assert_eq!(kana_token_to_romaji("はな", true), "hana");
        assert_eq!(kana_token_to_romaji("へや", true), "heya");

        // Mixed phrase with particles and non-particles
        let phrase = kana_phrase_to_romaji(&[
            KanaToken::word("わたし"),
            KanaToken::word(" "),
            KanaToken::particle("は"),
            KanaToken::word(" "),
            KanaToken::word("うみ"),
            KanaToken::word(" "),
            KanaToken::particle("へ"),
            KanaToken::word(" "),
            KanaToken::word("はしっ"),
            KanaToken::word("た"),
        ]);
        assert_eq!(phrase, "watashi wa umi e hashitta");
    }

    #[test]
    fn small_ke_counter_reads_ka_between_digits_or_kanji() {
        let ka_cases = [
            ("三ヶ月", "三ka月"),
            ("一ヶ月", "一ka月"),
            ("3ヶ月", "3ka月"),
            ("１２ヶ月", "１２ka月"),
            ("三ヶ所", "三ka所"),
            ("二ヶ国", "二ka国"),
            ("数ヶ月", "数ka月"),
            ("〇ヶ月", "〇ka月"),
        ];
        for (src, want) in ka_cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }

        // Cross-token counter ヶ between kanji also reads `ka`.
        let split = kana_phrase_to_romaji(&[
            KanaToken::word("三"),
            KanaToken::word("ヶ"),
            KanaToken::word("月"),
        ]);
        assert_eq!(split, "三ka月");

        // Outside digit/kanji surroundings, ヶ keeps its default `ke` reading.
        let ke_cases = [
            ("ヶ", "ke"),
            ("ヶ月", "ke月"),
            ("三ヶ", "三ke"),
            ("アヶ", "ake"),
        ];
        for (src, want) in ke_cases {
            assert_eq!(kana_to_romaji(src), want, "input: {src}");
        }
    }
}
