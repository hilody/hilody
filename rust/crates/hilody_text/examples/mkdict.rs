//! `mkdict <source dir> <output dir>`: compiles lindera dictionary sources
//! (`metadata.json`, `matrix.def`, `char.def`, `unk.def`, `*.csv`) into the
//! mmap tables the app loads. Used by `tool/dicts/build.py`.
use std::fs;
use std::path::PathBuf;

use lindera::dictionary::{DictionaryBuilder, Metadata};

fn main() -> Result<(), String> {
    let mut args = std::env::args_os().skip(1).map(PathBuf::from);
    let (Some(source), Some(out), None) = (args.next(), args.next(), args.next()) else {
        return Err("usage: mkdict <source dir> <output dir>".into());
    };
    let metadata = fs::read(source.join("metadata.json")).map_err(|e| e.to_string())?;
    let metadata = Metadata::load(&metadata).map_err(|e| e.to_string())?;
    DictionaryBuilder::new(metadata)
        .build_dictionary(&source, &out)
        .map_err(|e| e.to_string())
}
