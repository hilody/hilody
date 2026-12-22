//! Install a signed catalog's archive without touching live dictionary files.
use crate::error::{NativeError, NativeErrorKind as Kind};
use crate::guard::guarded;
use flutter_rust_bridge::frb;
use hilody_text::Cancel;
use sha2::{Digest, Sha256};
use std::collections::HashSet;
use std::fs::{self, File};
use std::io::{Read, Seek, Write};
use std::path::{Path, PathBuf};

#[frb(opaque)]
pub struct DictionaryJob {
    stop: Cancel,
}

impl DictionaryJob {
    #[frb(sync)]
    pub fn new() -> Self {
        Self {
            stop: Cancel::new(),
        }
    }

    #[frb(sync)]
    pub fn cancel(&self) {
        self.stop.cancel();
    }
}

#[frb(ignore)]
impl Default for DictionaryJob {
    fn default() -> Self {
        Self::new()
    }
}

fn active(stop: &Cancel) -> Result<(), NativeError> {
    if stop.is_cancelled() {
        Err(NativeError::new(Kind::Cancelled, "dictionary", true))
    } else {
        Ok(())
    }
}

fn corrupt(_: impl std::fmt::Display) -> NativeError {
    NativeError::new(Kind::Corrupt, "archive", false)
}

struct Staging(PathBuf);
impl Drop for Staging {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// Returns the actual extracted size. Destination must be absent.
pub fn install_dictionary(
    archive: String,
    destination: String,
    sha256: String,
    unpacked_bytes: u32,
    job: &DictionaryJob,
) -> Result<u32, NativeError> {
    guarded(|| {
        let mut input = File::open(archive)?;
        let mut hash = Sha256::new();
        let mut buf = [0; 32768];
        loop {
            active(&job.stop)?;
            let n = input.read(&mut buf)?;
            if n == 0 {
                break;
            }
            hash.update(&buf[..n]);
        }
        if !(sha256.len() == 64
            && sha256.bytes().all(|b| b.is_ascii_hexdigit())
            && hash.finalize().iter().enumerate().all(|(i, byte)| {
                let offset = 2 * i;
                u8::from_str_radix(&sha256[offset..offset + 2], 16) == Ok(*byte)
            }))
        {
            return Err(NativeError::new(Kind::Corrupt, "checksum", false));
        }
        input.rewind()?;
        let dest = Path::new(&destination);
        if dest.try_exists()? {
            return Err(std::io::Error::from(std::io::ErrorKind::AlreadyExists).into());
        }
        let mut zip = zip::ZipArchive::new(input).map_err(corrupt)?;
        if zip.is_empty() || zip.len() > 64 || zip.has_duplicate_names() {
            return Err(corrupt("entries"));
        }
        let tmp = dest.with_extension("tmp");
        fs::create_dir(&tmp)?;
        let staging = Staging(tmp);
        let mut size = 0;
        // Names that differ only by case are one file on some disks.
        let mut names = HashSet::new();
        for i in 0..zip.len() {
            active(&job.stop)?;
            let mut entry = zip.by_index(i).map_err(corrupt)?;
            let name = entry.name().map_err(corrupt)?;
            if !entry.is_file()
                || entry
                    .unix_mode()
                    .is_some_and(|m| !matches!(m & 0o170000, 0 | 0o100000))
                || name.contains(['\\', ':', '\0'])
                || name.split('/').any(|p| matches!(p, "" | "." | ".."))
                || !names.insert(name.to_lowercase())
            {
                return Err(corrupt("path"));
            }
            let path = staging.0.join(name.as_ref());
            fs::create_dir_all(path.parent().ok_or_else(|| corrupt("path"))?)?;
            let mut out = File::create_new(path)?;
            loop {
                active(&job.stop)?;
                let n = entry.read(&mut buf).map_err(corrupt)?;
                if n == 0 {
                    break;
                }
                size += n as u32;
                if size > unpacked_bytes.min(256 * 1024 * 1024) {
                    return Err(NativeError::new(Kind::TooLarge, "dictionary", false));
                }
                out.write_all(&buf[..n])?;
            }
            out.sync_all()?;
        }
        active(&job.stop)?;
        #[cfg(unix)]
        File::open(&staging.0)?.sync_all()?;
        fs::rename(&staging.0, dest)?;
        Ok(size)
    })
}
