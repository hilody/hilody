//! The zh engine over a small dictionary generated from the pack sources
//! (`tool/dicts/build.py fixture`), costs included.
use hilody_text::zh::{load_dictionary, unload};
use hilody_text::{read_lines, Cancel, Lang};
mod support;
use support::Fixture;

#[test]
fn loaded_and_unloaded() {
    let fixture = Fixture::zh("smoke");
    load_dictionary(&fixture.path()).expect("load jieba");
    let read = || read_lines(&["還給你音樂".into()], Lang::Zh, &Cancel::new());
    assert_eq!(
        read().lines[0].as_ref().and_then(|r| r.text.as_deref()),
        Some("huángěi nǐ yīnyuè")
    );
    unload();
    assert_eq!(read().lines, [None]);
}
