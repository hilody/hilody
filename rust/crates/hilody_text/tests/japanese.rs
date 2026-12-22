//! Small local IPADIC fixture. The builder is re-exported by lindera.
use std::fs;

use hilody_text::ja::{load_dictionary, unload, LoadError};
use hilody_text::{read_lines, Cancel, Lang, LineReadingOut, RubyOut, SegmentOut};
mod support;
use support::Fixture;

fn read(line: &str) -> LineReadingOut {
    read_lines(&[line.into()], Lang::Ja, &Cancel::new())
        .lines
        .remove(0)
        .expect("Japanese reading")
}

// The only successful installation in this test process. Keep all assertions
// that depend on the global dictionary in this one test.
#[test]
fn japanese_song_and_unloaded_fallback() {
    let fixture = Fixture::new("song");
    load_dictionary(&fixture.path()).expect("load IPADIC");

    assert!(!fixture.0.join("v1.loading").exists());
    load_dictionary(&fixture.path()).expect("reload IPADIC");
    assert!(read_lines(&["君".into()], Lang::Ja, &Cancel::new()).used_dictionary);
    let mut failures = Vec::new();
    for case in include_str!("fixtures/japanese.tsv").lines() {
        let fields: Vec<_> = case.split('\t').collect();
        let [source, romaji, ruby] = fields[..] else {
            panic!("invalid case {case}")
        };
        let out = read(source);
        // A segment never takes the space around its word, also where the
        // apostrophe after ん was dropped.
        let units: Vec<u16> = out
            .text
            .as_deref()
            .unwrap_or_default()
            .encode_utf16()
            .collect();
        for s in &out.segments {
            let piece =
                String::from_utf16_lossy(&units[s.read_start as usize..s.read_end as usize]);
            if piece.trim() != piece {
                failures.push(format!("{source}: segment {piece:?}"));
            }
        }
        let annotations = out
            .ruby
            .iter()
            .map(|r| r.text.as_str())
            .collect::<Vec<_>>()
            .join(",");
        if out.text.as_deref() != Some(romaji) || annotations != ruby.trim_matches('-') {
            failures.push(format!("{case} got {:?} / {annotations}", out.text));
        }
    }
    assert!(failures.is_empty(), "{}", failures.join("\n"));

    // The fixture tokenizes each kana and combining mark independently.
    for (input, expected) in [("ガ", "ga"), ("キャ", "kya"), ("ｶﾞ", "ga"), ("ギャ", "gya")]
    {
        let out = read(input);
        assert_eq!(out.text.as_deref(), Some(expected));
        assert_eq!(
            out.segments,
            vec![SegmentOut {
                src_start: 0,
                src_end: input.encode_utf16().count() as u32,
                read_start: 0,
                read_end: expected.len() as u32,
            }]
        );
    }
    let prefixed = read("🎵ガキャ");
    assert_eq!(prefixed.text.as_deref(), Some("🎵 ga kya"));
    assert_eq!(
        &prefixed.segments[1..],
        &[
            SegmentOut {
                src_start: 2,
                src_end: 4,
                read_start: 3,
                read_end: 5
            },
            SegmentOut {
                src_start: 4,
                src_end: 6,
                read_start: 6,
                read_end: 9
            },
        ]
    );
    let mixed = read("🎵お祝い 走った");
    assert_eq!(mixed.text.as_deref(), Some("🎵 oiwai hashitta"));
    assert_eq!(
        mixed.ruby,
        vec![
            RubyOut {
                start: 3,
                end: 4,
                text: "いわ".into()
            },
            RubyOut {
                start: 6,
                end: 7,
                text: "はし".into()
            },
        ]
    );
    assert_eq!(
        mixed.segments,
        vec![
            SegmentOut {
                src_start: 0,
                src_end: 2,
                read_start: 0,
                read_end: 2
            },
            SegmentOut {
                src_start: 2,
                src_end: 5,
                read_start: 3,
                read_end: 8
            },
            SegmentOut {
                src_start: 6,
                src_end: 8,
                read_start: 9,
                read_end: 15
            },
            SegmentOut {
                src_start: 8,
                src_end: 9,
                read_start: 15,
                read_end: 17
            },
        ]
    );
    assert_eq!(
        read("取り戻す").ruby,
        vec![
            RubyOut {
                start: 0,
                end: 1,
                text: "と".into()
            },
            RubyOut {
                start: 2,
                end: 3,
                text: "もど".into()
            },
        ]
    );
    unload();
    assert!(!read_lines(&["君".into()], Lang::Ja, &Cancel::new()).used_dictionary);
    let fallback = read("君はカフェへ");
    assert_eq!(fallback.text.as_deref(), Some("君hakafehe"));
    assert!(fallback.ruby.is_empty());
    assert_eq!(read("きっと").text.as_deref(), Some("kitto"));
}

#[test]
fn stale_marker_blocks_load_and_survives() {
    let fixture = Fixture::new("marker");
    let marker = fixture.0.join("v1.loading");
    fs::write(&marker, []).expect("simulate abort");
    assert!(matches!(
        load_dictionary(&fixture.path()),
        Err(LoadError::DictCrashed)
    ));
    assert!(marker.exists());
}

#[test]
fn corrupt_or_truncated_tables_fail_without_leaving_a_marker() {
    let fixture = Fixture::new("bad");
    for name in [
        "metadata.json",
        "dict.trie",
        "dict.words",
        "dict.wordsidx",
        "dict.vals",
        "dict.valsidx",
        "matrix.mtx",
        "unk.bin",
        "char_def.bin",
    ] {
        let path = fixture.path().join(name);
        let original = fs::read(&path).expect("fixture file");
        fs::write(&path, &original[..original.len() / 2]).expect("truncate");
        assert!(
            matches!(load_dictionary(&fixture.path()), Err(LoadError::Corrupt(_))),
            "{name}"
        );
        assert!(!fixture.0.join("v1.loading").exists());
        fs::write(path, original).expect("restore");
    }
    fs::write(fixture.path().join("dict.trie"), [255; 64]).expect("corrupt trie");
    assert!(matches!(
        load_dictionary(&fixture.path()),
        Err(LoadError::Corrupt(_))
    ));
}

#[test]
fn missing_directory_is_io_and_clears_marker() {
    let fixture = Fixture::new("missing");
    let missing = fixture.0.join("absent");
    assert!(matches!(load_dictionary(&missing), Err(LoadError::Io(_))));
    assert!(!fixture.0.join("absent.loading").exists());
}
