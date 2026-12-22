use hilody_bridge::api::dictionary::{install_dictionary, DictionaryJob};
use hilody_bridge::error::{NativeError, NativeErrorKind as Kind};
use sha2::{Digest, Sha256};
use std::io::{Cursor, Write};
use std::{fs, path::PathBuf};
use zip::{write::SimpleFileOptions, ZipWriter};

struct Fixture(PathBuf);

impl Fixture {
    fn new(name: &str) -> Self {
        let path = std::env::temp_dir().join(format!("hilody-dict-{}-{name}", std::process::id()));
        fs::create_dir(&path).expect("create fixture");
        Self(path)
    }
    fn run(
        &self,
        bytes: &[u8],
        limit: u32,
        bad: bool,
        job: &DictionaryJob,
    ) -> Result<u32, NativeError> {
        let path = self.0.join("dict.zip");
        fs::write(&path, bytes).expect("write archive");
        let hash = if bad {
            "0".repeat(64)
        } else {
            use std::fmt::Write as _;
            let mut hex = String::new();
            for b in Sha256::digest(bytes) {
                write!(hex, "{b:02x}").expect("write digest");
            }
            hex
        };
        let result = install_dictionary(
            path.display().to_string(),
            self.0.join("version").display().to_string(),
            hash,
            limit,
            job,
        );
        assert!(!self.0.join("version.tmp").exists());
        result
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn archive(names: &[&str]) -> Vec<u8> {
    let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
    for name in names {
        let opts =
            SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);
        if *name == "symlink" {
            zip.add_symlink(*name, "outside", opts)
                .expect("write symlink");
        } else {
            zip.start_file(*name, opts).expect("start entry");
            zip.write_all(&[42; 65536]).expect("write entry");
        }
    }
    zip.finish().expect("finish archive").into_inner()
}

#[test]
fn checksum_mismatch() {
    let f = Fixture::new("install");
    let bytes = archive(&["a/file"]);
    let job = DictionaryJob::new();
    assert_eq!(
        f.run(&bytes, 65536, true, &job).unwrap_err().detail,
        "checksum"
    );
}

#[test]
fn cancellation() {
    let f = Fixture::new("cancel");
    let bytes = archive(&["a/file"]);
    let job = DictionaryJob::new();
    job.cancel();
    assert_eq!(
        f.run(&bytes, 65536, false, &job).unwrap_err().kind,
        Kind::Cancelled
    );
}

#[test]
fn immutable_install() {
    let f = Fixture::new("immutable");
    let bytes = archive(&["a/file"]);
    let job = DictionaryJob::new();
    assert_eq!(
        f.run(&bytes, 65536, false, &job).expect("install archive"),
        65536
    );
    assert_eq!(
        fs::read(f.0.join("version/a/file")).expect("read installed file"),
        vec![42; 65536]
    );
    assert!(f.run(&bytes, 65536, false, &job).is_err());
}

#[test]
fn reject_unsafe_names() {
    let f = Fixture::new("paths");
    for name in [
        "../evil",
        "/absolute",
        "a\\evil",
        "C:/evil",
        "symlink",
        "dir/",
    ] {
        assert_eq!(
            f.run(&archive(&[name]), 65536, false, &DictionaryJob::new())
                .unwrap_err()
                .kind,
            Kind::Corrupt,
            "{name}"
        );
    }
}

#[test]
fn reject_duplicate() {
    let f = Fixture::new("duplicate");
    let mut bytes = archive(&["abc", "xyz"]);
    for i in 0..bytes.len() - 2 {
        if &bytes[i..i + 3] == b"xyz" {
            bytes[i..i + 3].copy_from_slice(b"abc");
        }
    }
    assert_eq!(
        f.run(&bytes, u32::MAX, false, &DictionaryJob::new())
            .unwrap_err()
            .kind,
        Kind::Corrupt
    );
}

#[test]
fn reject_names_that_differ_by_case() {
    let f = Fixture::new("case");
    let bytes = archive(&["Data", "data"]);
    assert_eq!(
        f.run(&bytes, u32::MAX, false, &DictionaryJob::new())
            .unwrap_err()
            .kind,
        Kind::Corrupt
    );
}

/// One entry of `mib` MiB of zeros.
fn big_archive(mib: usize) -> Vec<u8> {
    let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
    zip.start_file("big", SimpleFileOptions::default())
        .expect("start entry");
    let block = vec![0; 1 << 20];
    for _ in 0..mib {
        zip.write_all(&block).expect("write entry");
    }
    zip.finish().expect("finish archive").into_inner()
}

#[test]
fn cancel_while_extracting() {
    let f = Fixture::new("cancel-extract");
    let bytes = big_archive(64);
    let job = DictionaryJob::new();
    let started = f.0.join("version.tmp/big");
    // One MiB short: without the check inside the read loop the entry runs into
    // the limit and the error is TooLarge.
    let result = std::thread::scope(|s| {
        let run = s.spawn(|| f.run(&bytes, 63 << 20, false, &job));
        while !started.exists() && !run.is_finished() {
            std::thread::yield_now();
        }
        job.cancel();
        run.join().expect("join installer")
    });
    assert_eq!(result.unwrap_err().kind, Kind::Cancelled);
    assert!(!f.0.join("version").exists());
}

#[test]
fn hard_unpacked_ceiling() {
    let f = Fixture::new("ceiling");
    assert_eq!(
        f.run(&big_archive(257), u32::MAX, false, &DictionaryJob::new())
            .unwrap_err()
            .kind,
        Kind::TooLarge
    );
}

#[test]
fn entry_count() {
    let f = Fixture::new("limits");
    let names: Vec<_> = (0..65).map(|n| n.to_string()).collect();
    let bytes = archive(&names.iter().map(String::as_str).collect::<Vec<_>>());
    assert_eq!(
        f.run(&bytes, u32::MAX, false, &DictionaryJob::new())
            .unwrap_err()
            .kind,
        Kind::Corrupt
    );
}

#[test]
fn cumulative_limit() {
    let f = Fixture::new("total");
    let bytes = archive(&["a", "b"]);
    assert_eq!(
        f.run(&bytes, 65537, false, &DictionaryJob::new())
            .unwrap_err()
            .kind,
        Kind::TooLarge
    );
}

#[test]
fn dishonest_unpacked_size() {
    let f = Fixture::new("bomb");
    let mut bomb = archive(&["a"]);
    let cd = bomb
        .windows(4)
        .position(|s| s == b"PK\x01\x02")
        .expect("find central directory");
    for offset in [22, cd + 24] {
        bomb[offset..offset + 4].copy_from_slice(&32768u32.to_le_bytes());
    }
    assert_eq!(
        f.run(&bomb, 100, false, &DictionaryJob::new())
            .unwrap_err()
            .kind,
        Kind::TooLarge
    );
    assert!(!f.0.join("version").exists());
}
