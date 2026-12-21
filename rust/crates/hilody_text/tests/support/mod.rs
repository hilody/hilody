use lindera::dictionary::{DictionaryBuilder, Metadata};
use std::fs;
use std::path::{Path, PathBuf};

pub struct Fixture(pub PathBuf);

impl Fixture {
    pub fn new(test: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("hilody-ja-{}-{test}", std::process::id()));
        fs::create_dir(&dir).expect("fresh fixture");
        let fixture = Self(dir);
        let input = Path::new(env!("CARGO_MANIFEST_DIR")).join("../hilody_text/tests/ipadic");
        DictionaryBuilder::new(Metadata {
            name: "ipadic".into(),
            ..Metadata::default()
        })
        .build_dictionary(&input, &fixture.path())
        .expect("local IPADIC");
        fixture
    }
    pub fn path(&self) -> PathBuf {
        self.0.join("v1")
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}
