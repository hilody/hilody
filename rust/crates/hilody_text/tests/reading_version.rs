//! Pins what the engine reads from the fixtures to [`READING_VERSION`].
use hilody_text::{ja, read_lines, zh, Cancel, Lang, READING_VERSION};
mod support;
use support::Fixture;

const PINNED: (u32, u64) = (4, 0x52f8d2809dbe135e);

fn sources(fixture: &str) -> Vec<String> {
    fixture
        .lines()
        .map(|l| l.split('\t').next().unwrap_or_default().to_owned())
        .collect()
}

// FNV-1a: the standard hasher may change between Rust releases.
fn hash(hash: u64, text: &str) -> u64 {
    text.bytes().fold(hash, |h, b| {
        (h ^ u64::from(b)).wrapping_mul(0x0000_0100_0000_01b3)
    })
}

#[test]
fn output_changes_only_with_the_reading_version() {
    let japanese = sources(include_str!("fixtures/japanese.tsv"));
    let chinese: Vec<String> = [
        include_str!("fixtures/chinese.tsv"),
        include_str!("fixtures/zh_poly.tsv"),
        include_str!("fixtures/zh_lines.txt"),
    ]
    .into_iter()
    .flat_map(sources)
    .collect();
    let korean = sources(include_str!("fixtures/ko_rr.tsv"));
    let ipadic = Fixture::new("version-ja");
    let jieba = Fixture::zh("version-zh");

    // The bundled corrections change readings without any code change.
    let mut got = hash(
        0xcbf2_9ce4_8422_2325,
        include_str!("../data/ja_user_dict.csv"),
    );
    let mut add = |texts: &[String], lang| {
        let batch = read_lines(texts, lang, &Cancel::new());
        got = hash(got, &format!("{:?}", batch.lines));
    };
    add(&japanese, Lang::Ja);
    add(&korean, Lang::Ko);
    ja::load_dictionary(&ipadic.path()).expect("IPADIC");
    zh::load_dictionary(&jieba.path()).expect("jieba");
    add(&japanese, Lang::Ja);
    add(&chinese, Lang::Zh);

    assert_eq!(
        (READING_VERSION, got),
        PINNED,
        "Readings or their fixtures changed. Raise READING_VERSION in src/lib.rs \
         (stored readings are then read again), then set PINNED to \
         ({READING_VERSION}, {got:#x})."
    );
}
