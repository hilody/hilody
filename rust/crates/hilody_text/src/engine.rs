//! What the dictionary languages share: the versioned mmap directory, the
//! loading marker and the lock that keeps a batch and `unload` apart.
use std::fs::{self, File};
use std::io::{ErrorKind, Read, Seek, SeekFrom};
use std::path::Path;
use std::sync::RwLock;

use lindera::dictionary::Dictionary;

use crate::{Cancel, LineReadingOut, ReadingBatch};

#[derive(Debug)]
pub enum LoadError {
    DictCrashed,
    Io(std::io::Error),
    Corrupt(String),
}

/// Install a dictionary atomically. Never write to mapped files in place.
/// A process abort leaves a marker specific to this version, so another
/// version can still load. A normal failure leaves the old engine intact.
pub(crate) fn install<T>(
    slot: &RwLock<Option<T>>,
    path: &Path,
    open: fn(&Path) -> Result<T, LoadError>,
) -> Result<(), LoadError> {
    // Phase 3 verifies the signature and SHA-256. Avoid a full table scan and catch panics per line.
    let mut engine = slot.write().unwrap_or_else(|e| e.into_inner());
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
        .unwrap_or_else(|_| Err(LoadError::Corrupt("invalid dictionary data".into())));
    fs::remove_file(marker).map_err(LoadError::Io)?;
    *engine = Some(result?);
    Ok(())
}

/// Maps the lindera tables in `path`, which must be the dictionary `name` with
/// at least `details` columns per word.
pub(crate) fn open_dictionary(
    path: &Path,
    name: &str,
    details: usize,
) -> Result<Dictionary, LoadError> {
    let dict = Dictionary::load_from_path_with_options(path, true).map_err(|e| match e.kind() {
        lindera::error::LinderaErrorKind::Io => LoadError::Io(std::io::Error::other(e)),
        _ => LoadError::Corrupt(e.to_string()),
    })?;
    if dict.metadata.name != name || !valid_tables(&dict, path, details).map_err(LoadError::Io)? {
        return Err(LoadError::Corrupt(format!("invalid {name} tables")));
    }
    Ok(dict)
}

// Lindera validates trie and matrix headers but reads the headerless tables
// lazily. Check their final records without faulting the whole mmap into RAM.
// The installer verifies the digest before publishing the directory.
fn valid_tables(dict: &Dictionary, path: &Path, details: usize) -> std::io::Result<bool> {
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
    Ok(u32::from_le_bytes(last) as usize == count && dict.word_details(count - 1).len() >= details)
}

pub(crate) fn unload<T>(slot: &RwLock<Option<T>>) {
    *slot.write().unwrap_or_else(|e| e.into_inner()) = None;
}

/// Reads a batch under one read lock, so `unload` waits for all of it.
pub(crate) fn read_batch<T>(
    slot: &RwLock<Option<T>>,
    texts: &[String],
    cancel: &Cancel,
    read_line: impl Fn(&str, Option<&T>) -> Option<LineReadingOut>,
) -> ReadingBatch {
    let engine = slot.read().unwrap_or_else(|e| e.into_inner());
    ReadingBatch {
        used_dictionary: engine.is_some(),
        lines: crate::read_lines_with(texts, cancel, |line| read_line(line, engine.as_ref())),
    }
}

/// Han characters, with the iteration mark and the ideographic zero.
pub(crate) fn han(c: char) -> bool {
    matches!(c as u32, 0x3005 | 0x3007 | 0x3400..=0x4dbf | 0x4e00..=0x9fff | 0xf900..=0xfaff | 0x20000..=0x323af)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_panic_while_opening_is_corrupt_and_leaves_the_old_engine() {
        let dir = std::env::temp_dir().join(format!("hilody-panic-{}", std::process::id()));
        fs::create_dir_all(&dir).expect("temporary directory");
        let slot = RwLock::new(Some(1));
        let result = install(&slot, &dir.join("v1"), |_| panic!("bad table"));
        let marker_left = dir.join("v1.loading").exists();
        fs::remove_dir_all(&dir).expect("clean up");
        assert!(matches!(result, Err(LoadError::Corrupt(_))));
        assert!(!marker_left);
        assert_eq!(*slot.read().expect("not poisoned"), Some(1));
    }
}
