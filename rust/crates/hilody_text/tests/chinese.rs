//! The zh engine over a small dictionary generated from the pack sources
//! (`tool/dicts/build.py fixture`), costs included.
use std::fs;

use hilody_text::zh::{load_dictionary, unload, LoadError};
use hilody_text::{read_lines, Cancel, Lang, LineReadingOut, RubyOut, SegmentOut};
mod support;
use support::Fixture;

fn read(line: &str) -> LineReadingOut {
    read_lines(&[line.into()], Lang::Zh, &Cancel::new())
        .lines
        .remove(0)
        .expect("Chinese reading")
}

fn syllables(line: &str) -> String {
    let ruby: Vec<_> = read(line).ruby.into_iter().map(|r| r.text).collect();
    ruby.join(" ")
}

fn text(line: &str) -> String {
    read(line).text.expect("line text")
}

// `zhōng` as `zhong1`; an unmarked syllable is tone 5 and ü is v.
fn numbered(syllable: &str) -> String {
    const MARKS: [(&str, char); 6] = [
        ("āáǎà", 'a'),
        ("ēéěè", 'e'),
        ("īíǐì", 'i'),
        ("ōóǒò", 'o'),
        ("ūúǔù", 'u'),
        ("ǖǘǚǜ", 'v'),
    ];
    let mut tone = 5;
    let mut out: String = syllable
        .chars()
        .map(|c| {
            for (marked, base) in MARKS {
                if let Some(i) = marked.chars().position(|m| m == c) {
                    tone = i + 1;
                    return base;
                }
            }
            if c == 'ü' {
                'v'
            } else {
                c
            }
        })
        .collect();
    out.push_str(&tone.to_string());
    out
}

fn units(s: &str) -> u32 {
    s.encode_utf16().count() as u32
}

// The only successful installation in this test process. Keep all assertions
// that depend on the global dictionary in this one test.
#[test]
fn chinese_song_and_unloaded() {
    let fixture = Fixture::zh("song");
    // A phrase that changes length, which no current OpenCC entry does.
    let phrases = fixture.path().join("ts_phrases.tsv");
    let mut table = fs::read_to_string(&phrases).expect("table");
    table.push_str("甲乙丙\t音乐\n丁丁\t回来了\n");
    fs::write(&phrases, table).expect("table");
    load_dictionary(&fixture.path()).expect("load jieba");
    assert!(!fixture.0.join("v1.loading").exists());
    assert!(read_lines(&["你".into()], Lang::Zh, &Cancel::new()).used_dictionary);

    polyphones();
    for case in include_str!("fixtures/chinese.tsv").lines() {
        let (source, want) = case.split_once('\t').expect("case");
        assert_eq!(syllables(source), want, "{source}");
    }
    spacing();
    offsets();
    changed_length();

    // Nothing to read, and a line past the byte limit, stay empty.
    let long = "我".repeat(1365);
    let batch = read_lines(
        &[
            "Hello, world!".into(),
            "사랑해 かな".into(),
            "".into(),
            long.clone(),
            format!("{long}ab"),
        ],
        Lang::Zh,
        &Cancel::new(),
    );
    assert_eq!(
        batch.lines.iter().map(Option::is_some).collect::<Vec<_>>(),
        [false, false, false, true, false]
    );
    assert_eq!(batch.lines[3].as_ref().map(|r| r.ruby.len()), Some(1365));

    unload();
    let batch = read_lines(&["你好".into()], Lang::Zh, &Cancel::new());
    assert!(!batch.used_dictionary);
    assert_eq!(batch.lines, [None]);
}

fn polyphones() {
    let (mut toneless, mut toned) = (Vec::new(), 0);
    for case in include_str!("fixtures/zh_poly.tsv").lines() {
        let (source, want) = case.split_once('\t').expect("case");
        let got: Vec<_> = syllables(source).split(' ').map(numbered).collect();
        let got = got.join(" ");
        let strip = |s: &str| s.replace(|c: char| c.is_ascii_digit(), "");
        if strip(&got) != strip(want) {
            toneless.push(format!("{source}: {got}, want {want}"));
        }
        toned += usize::from(got == want);
    }
    // The known miss: 得 alone meaning "must".
    assert_eq!(toneless, ["我得走: wo3 de5 zou3, want wo3 dei3 zou3"]);
    assert_eq!(toned, 64);
}

fn spacing() {
    assert_eq!(text("我在等你回来，OK！"), "wǒ zài děng nǐ huílai，OK！");
    assert_eq!(text("月亮照亮小路"), "yuèliang zhàoliàng xiǎolù");
    assert_eq!(
        text("🎵我喜欢Hilody的音乐🎵"),
        "🎵 wǒ xǐhuan Hilody de yīnyuè 🎵"
    );
    assert_eq!(text("他说：“你好”（世界）"), "tā shuō：“nǐhǎo”（shìjiè）");
    assert_eq!(text("我们去西安看女儿"), "wǒmen qù xī'ān kàn nǚ'ér");
    assert_eq!(text("曲"), "qǔ");
    // ASCII quotes hug their text on both sides.
    assert_eq!(text("他说\"你好\"世界"), "tā shuō \"nǐhǎo\" shìjiè");
    // A variation selector leaves no space behind.
    assert_eq!(text("爱\u{fe0f}你"), "ài nǐ");
    let out = read("爱\u{fe0f}你");
    assert_eq!((out.segments[0].src_start, out.segments[0].src_end), (0, 2));
    // Kana and Hangul inside a Chinese line stay as written.
    assert_eq!(text("愛の歌を聴く 사랑 爱"), "ài の gē を tīng く 사랑 ài");
    // Traditional text reads through simplified lookup.
    assert_eq!(text("還給你音樂"), "huángěi nǐ yīnyuè");
    // Han with no reading is kept and gets no ruby.
    let strange = read("爱\u{3400}爱\u{2000b}");
    assert_eq!(strange.ruby.len(), 3);
    assert_eq!(strange.text.as_deref(), Some("ài qiū ài \u{2000b}"));
}

// Offsets are UTF-16 units of the original line, also past the BMP.
fn offsets() {
    let line = "🎵\u{20000} 愛你";
    let out = read(line);
    assert_eq!(out.text.as_deref(), Some("🎵 hē ài nǐ"));
    assert_eq!(
        out.ruby,
        [(2, 4, "hē"), (5, 6, "ài"), (6, 7, "nǐ")].map(|(start, end, text)| RubyOut {
            start,
            end,
            text: text.into()
        })
    );
    assert_eq!(
        out.segments,
        [(0, 2, 0, 2), (2, 4, 3, 5), (5, 6, 6, 8), (6, 7, 9, 11)].map(
            |(src_start, src_end, read_start, read_end)| SegmentOut {
                src_start,
                src_end,
                read_start,
                read_end
            }
        )
    );
    // Segments follow words, not characters.
    let out = read("喜歡你");
    assert_eq!(out.text.as_deref(), Some("xǐhuan nǐ"));
    assert_eq!(
        out.segments
            .iter()
            .map(|s| (s.src_start, s.src_end))
            .collect::<Vec<_>>(),
        [(0, 2), (2, 3)]
    );
}

fn changed_length() {
    for (source, pinyin) in [("甲乙丙", "yīnyuè"), ("丁丁", "huílai le")] {
        let line = format!("爱{source}爱");
        let out = read(&line);
        assert_eq!(out.text, Some(format!("ài {pinyin} ài")));
        let whole = (1, 1 + units(source));
        // One ruby and one segment cover the whole source phrase.
        assert_eq!(out.ruby.len(), 3, "{source}");
        assert_eq!((out.ruby[1].start, out.ruby[1].end), whole);
        assert_eq!(out.ruby[2].start, whole.1);
        assert_eq!(out.segments.len(), 3, "{source}");
        assert_eq!((out.segments[1].src_start, out.segments[1].src_end), whole);
        assert_eq!(out.segments[1].read_end, 3 + units(pinyin));
    }
}

#[test]
fn stale_marker_blocks_load_and_survives() {
    let fixture = Fixture::zh("marker");
    let marker = fixture.0.join("v1.loading");
    fs::write(&marker, []).expect("simulate abort");
    assert!(matches!(
        load_dictionary(&fixture.path()),
        Err(LoadError::DictCrashed)
    ));
    assert!(marker.exists());
}

#[test]
fn corrupt_or_foreign_dictionaries_fail_without_leaving_a_marker() {
    let fixture = Fixture::zh("bad");
    for (name, content) in [
        ("dict.words", &b"x"[..]),
        ("dict.trie", &[255; 64]),
        ("ts_chars.tsv", b"no tab"),
        ("ts_phrases.tsv", b"\xff\t\xff"),
    ] {
        let path = fixture.path().join(name);
        let original = fs::read(&path).expect("fixture file");
        fs::write(&path, content).expect("corrupt");
        assert!(
            matches!(load_dictionary(&fixture.path()), Err(LoadError::Corrupt(_))),
            "{name}"
        );
        assert!(!fixture.0.join("v1.loading").exists());
        fs::write(path, original).expect("restore");
    }
    // An IPADIC directory is not a Chinese dictionary.
    let ja = Fixture::new("zh-foreign");
    assert!(matches!(
        load_dictionary(&ja.path()),
        Err(LoadError::Corrupt(_))
    ));
    fs::remove_file(fixture.path().join("ts_chars.tsv")).expect("remove");
    assert!(matches!(
        load_dictionary(&fixture.path()),
        Err(LoadError::Io(_))
    ));
}
