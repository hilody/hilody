//! Dart API for on-device lyrics transliteration and dictionary catalog
//! signature verification.
//!
//! Transliteration runs on the [`pools::interactive`] pool because the user is
//! waiting on the lyrics sheet. Cancellation is cooperative via [`RomanizeJob`],
//! checked between lines.

use ed25519_dalek::{Signature, VerifyingKey};
use flutter_rust_bridge::frb;
use hilody_text::ja::{self, LoadError};
use hilody_text::{zh, Cancel, Lang, LineReadingOut, RubyOut, SegmentOut};

use crate::error::{NativeError, NativeErrorKind};
use crate::guard::guarded;
use crate::pools;

/// Ed25519 public key for verifying remote dictionary catalogs (`dicts.json.sig`).
///
/// Base64 (32 bytes): `bJNR5X6lyx3RndP0vtUCLMsNbE/pmOCwDh6sxQTvTZ4=`
const CATALOG_PUBLIC_KEY: [u8; 32] = [
    0x6c, 0x93, 0x51, 0xe5, 0x7e, 0xa5, 0xcb, 0x1d, 0xd1, 0x9d, 0xd3, 0xf4, 0xbe, 0xd5, 0x02, 0x2c,
    0xcb, 0x0d, 0x6c, 0x4f, 0xe9, 0x98, 0xe0, 0xb0, 0x0e, 0x1e, 0xac, 0xc5, 0x04, 0xef, 0x4d, 0x9e,
];

/// Handle that cancels one [`romanize_lines`] call. Opaque to Dart.
#[frb(opaque)]
pub struct RomanizeJob {
    cancel: Cancel,
}

impl RomanizeJob {
    #[frb(sync)]
    pub fn new() -> RomanizeJob {
        RomanizeJob {
            cancel: Cancel::new(),
        }
    }

    /// Stops transliteration before the next line. Safe to call before,
    /// during, or after [`romanize_lines`], and more than once.
    #[frb(sync)]
    pub fn cancel(&self) {
        self.cancel.cancel();
    }
}

#[frb(ignore)]
impl Default for RomanizeJob {
    fn default() -> Self {
        Self::new()
    }
}

/// Language selector passed across the bridge. Mirrors `hilody_text::Lang`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TextLangDto {
    Ja,
    Zh,
    Ko,
}

#[frb(ignore)]
impl From<TextLangDto> for Lang {
    fn from(lang: TextLangDto) -> Self {
        match lang {
            TextLangDto::Ja => Lang::Ja,
            TextLangDto::Zh => Lang::Zh,
            TextLangDto::Ko => Lang::Ko,
        }
    }
}

/// One ruby annotation positioned at `[start, end)` (UTF-16 code units).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RubySpanDto {
    pub start: u32,
    pub end: u32,
    pub text: String,
}

#[frb(ignore)]
impl From<RubyOut> for RubySpanDto {
    fn from(r: RubyOut) -> Self {
        Self {
            start: r.start,
            end: r.end,
            text: r.text,
        }
    }
}

/// Alignment between `[src_start, src_end)` of the input line and
/// `[read_start, read_end)` of [`LineReadingDto::text`] (UTF-16 code units).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReadingSegmentDto {
    pub src_start: u32,
    pub src_end: u32,
    pub read_start: u32,
    pub read_end: u32,
}

#[frb(ignore)]
impl From<SegmentOut> for ReadingSegmentDto {
    fn from(s: SegmentOut) -> Self {
        Self {
            src_start: s.src_start,
            src_end: s.src_end,
            read_start: s.read_start,
            read_end: s.read_end,
        }
    }
}

/// Transliteration result for a single lyrics line.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LineReadingDto {
    pub ruby: Vec<RubySpanDto>,
    pub text: Option<String>,
    pub segments: Vec<ReadingSegmentDto>,
}

#[frb(ignore)]
impl From<LineReadingOut> for LineReadingDto {
    fn from(r: LineReadingOut) -> Self {
        Self {
            ruby: r.ruby.into_iter().map(Into::into).collect(),
            text: r.text,
            segments: r.segments.into_iter().map(Into::into).collect(),
        }
    }
}

/// Load an immutable, unpacked IPADIC directory on the interactive pool.
pub fn load_ja_dictionary(path: String) -> Result<(), NativeError> {
    load_on_interactive(path, "IPADIC", ja::load_dictionary)
}

/// Load an immutable, unpacked zh-jieba directory on the interactive pool.
pub fn load_zh_dictionary(path: String) -> Result<(), NativeError> {
    load_on_interactive(path, "zh-jieba", zh::load_dictionary)
}

fn load_on_interactive(
    path: String,
    name: &'static str,
    load: fn(&std::path::Path) -> Result<(), LoadError>,
) -> Result<(), NativeError> {
    run_on_interactive(move || {
        load(std::path::Path::new(&path)).map_err(|err| match err {
            LoadError::DictCrashed => NativeError::new(
                NativeErrorKind::DictCrashed,
                format!("previous {name} load did not finish"),
                false,
            ),
            LoadError::Io(err) => err.into(),
            LoadError::Corrupt(detail) => NativeError::new(NativeErrorKind::Corrupt, detail, false),
        })
    })
}

/// Wait for active batches before releasing the dictionary mapping.
pub fn unload_text(lang: TextLangDto) -> Result<(), NativeError> {
    run_on_interactive(move || {
        match lang {
            TextLangDto::Ja => ja::unload(),
            TextLangDto::Zh => zh::unload(),
            TextLangDto::Ko => {}
        }
        Ok(())
    })
}

/// Version of the readings [`romanize_lines`] produces.
#[frb(sync)]
pub fn reading_version() -> u32 {
    hilody_text::READING_VERSION
}

/// On-disk format accepted by this version of lindera.
#[frb(sync)]
pub fn dictionary_format_version() -> u32 {
    ja::DICTIONARY_FORMAT_VERSION
}

/// Dictionary availability is sampled under the same read lock as the lines.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReadingBatchDto {
    pub lines: Vec<Option<LineReadingDto>>,
    pub used_dictionary: bool,
}

const MAX_LINES: usize = 20_000;
const MAX_BATCH_BYTES: usize = 4 * 1024 * 1024;

/// Transliterates `texts` in `lang` on the `interactive` worker pool.
///
/// Returns one entry per input line in the same order (`None` when a line has
/// no reading or fails). Returns a transient `Cancelled` error when `job` is
/// cancelled before or during the batch.
pub fn romanize_lines(
    texts: Vec<String>,
    lang: TextLangDto,
    job: &RomanizeJob,
) -> Result<ReadingBatchDto, NativeError> {
    if texts.len() > MAX_LINES
        || texts
            .iter()
            .try_fold(MAX_BATCH_BYTES, |remaining, line| {
                remaining.checked_sub(line.len())
            })
            .is_none()
    {
        return Err(NativeError::new(
            NativeErrorKind::TooLarge,
            "romanization batch exceeds 20,000 lines or 4 MiB",
            false,
        ));
    }
    let cancel = job.cancel.clone();
    run_on_interactive(move || {
        if cancel.is_cancelled() {
            return Err(NativeError::new(
                NativeErrorKind::Cancelled,
                "romanization cancelled",
                true,
            ));
        }
        let readings = hilody_text::read_lines(&texts, lang.into(), &cancel);
        if cancel.is_cancelled() {
            return Err(NativeError::new(
                NativeErrorKind::Cancelled,
                "romanization cancelled",
                true,
            ));
        }
        Ok(ReadingBatchDto {
            used_dictionary: readings.used_dictionary,
            lines: readings
                .lines
                .into_iter()
                .map(|opt| opt.map(Into::into))
                .collect(),
        })
    })
}

/// Verifies the detached Ed25519 signature `sig` over `json` using the
/// pinned Hilody dictionary catalog public key.
pub fn verify_catalog(json: Vec<u8>, sig: Vec<u8>) -> bool {
    verify_with_key(&CATALOG_PUBLIC_KEY, &json, &sig)
}

fn verify_with_key(public_key: &[u8; 32], message: &[u8], sig: &[u8]) -> bool {
    let Ok(verifying_key) = VerifyingKey::from_bytes(public_key) else {
        return false;
    };
    let Ok(signature) = Signature::from_slice(sig) else {
        return false;
    };
    verifying_key.verify_strict(message, &signature).is_ok()
}

fn run_on_interactive<T: Send>(
    work: impl FnOnce() -> Result<T, NativeError> + Send,
) -> Result<T, NativeError> {
    pools::interactive().install(|| guarded(work))
}

#[cfg(test)]
#[path = "../../../hilody_text/tests/support/mod.rs"]
mod support;

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey, Verifier};

    #[test]
    fn romanize_lines_ko_runs_on_interactive_pool_and_returns_dtos() {
        let on_interactive = run_on_interactive(|| {
            Ok(std::thread::current()
                .name()
                .is_some_and(|n| n.starts_with("hilody-interactive-")))
        })
        .expect("pool probe");
        assert!(on_interactive);

        let texts = vec![
            "사랑해".to_string(),
            "English only".to_string(),
            "🎵 보고 싶다".to_string(),
        ];
        let out = romanize_lines(texts, TextLangDto::Ko, &RomanizeJob::new()).expect("romanize ko");
        assert!(!out.used_dictionary);
        let out = out.lines;
        assert_eq!(out.len(), 3);

        let first = out[0].as_ref().expect("korean reading");
        assert!(first.ruby.is_empty());
        assert_eq!(first.text.as_deref(), Some("saranghae"));
        assert_eq!(
            first.segments,
            vec![ReadingSegmentDto {
                src_start: 0,
                src_end: 3,
                read_start: 0,
                read_end: 9,
            }]
        );

        assert!(out[1].is_none());

        let third = out[2].as_ref().expect("emoji + korean reading");
        assert_eq!(third.text.as_deref(), Some("🎵 bogo sipda"));
        assert_eq!(
            third.segments,
            vec![
                ReadingSegmentDto {
                    src_start: 3,
                    src_end: 5,
                    read_start: 3,
                    read_end: 7,
                },
                ReadingSegmentDto {
                    src_start: 6,
                    src_end: 8,
                    read_start: 8,
                    read_end: 13,
                },
            ]
        );
    }

    #[test]
    fn japanese_dictionary_lifecycle_and_kana_fallback() {
        let fixture = support::Fixture::new("bridge");
        load_ja_dictionary(fixture.path().to_string_lossy().into_owned()).expect("install");
        let loaded = romanize_lines(
            vec!["夜空の星".into()],
            TextLangDto::Ja,
            &RomanizeJob::new(),
        )
        .expect("IPADIC");
        assert!(loaded.used_dictionary);
        assert_eq!(
            loaded.lines[0].as_ref().and_then(|r| r.text.as_deref()),
            Some("yozora no hoshi")
        );
        unload_text(TextLangDto::Ja).expect("unload");
        let ja = romanize_lines(
            vec!["夜空の星".into()],
            TextLangDto::Ja,
            &RomanizeJob::new(),
        )
        .expect("kana fallback");
        assert_eq!(
            ja.lines[0].as_ref().and_then(|r| r.text.as_deref()),
            Some("夜空no星")
        );

        assert!(!ja.used_dictionary);
    }

    #[test]
    fn chinese_dictionary_lifecycle() {
        let read = || {
            romanize_lines(
                vec!["你好世界".into()],
                TextLangDto::Zh,
                &RomanizeJob::new(),
            )
            .expect("zh")
        };
        let fixture = support::Fixture::zh("bridge-zh");
        load_zh_dictionary(fixture.path().to_string_lossy().into_owned()).expect("install");
        let loaded = read();
        assert!(loaded.used_dictionary);
        assert_eq!(
            loaded.lines[0].as_ref().and_then(|r| r.text.as_deref()),
            Some("nǐhǎo shìjiè")
        );
        unload_text(TextLangDto::Zh).expect("unload");
        let unloaded = read();
        assert!(!unloaded.used_dictionary);
        assert_eq!(unloaded.lines, vec![None]);
    }

    #[test]
    fn romanization_batch_limits_count_utf8_bytes_and_lines() {
        let read = |texts| romanize_lines(texts, TextLangDto::Zh, &RomanizeJob::new());
        assert!(read(vec![String::new(); 20_000]).is_ok());
        assert_eq!(
            read(vec![String::new(); 20_001])
                .expect_err("line count")
                .kind,
            NativeErrorKind::TooLarge
        );
        let mut lines = vec!["あ".repeat(1365) + "a"; 1024];
        assert!(read(lines.clone()).is_ok());
        lines[0].push('a');
        assert_eq!(
            read(lines).expect_err("UTF-8 bytes").kind,
            NativeErrorKind::TooLarge
        );
    }

    #[test]
    fn cancelled_romanize_job_returns_transient_cancelled_error() {
        let job = RomanizeJob::new();
        job.cancel();
        let err = romanize_lines(vec!["사랑해".into()], TextLangDto::Ko, &job).unwrap_err();
        assert_eq!(err.kind, NativeErrorKind::Cancelled);
        assert!(err.transient);
    }

    #[test]
    fn panic_on_interactive_pool_becomes_permanent_panic_error() {
        let err =
            run_on_interactive(|| -> Result<(), NativeError> { panic!("text bug") }).unwrap_err();
        assert_eq!(err.kind, NativeErrorKind::Panic);
        assert_eq!(err.detail, "text bug");
        assert!(!err.transient);
    }

    #[test]
    fn catalog_public_key_matches_pinned_base64_and_parses() {
        const WANT_B64: &str = "bJNR5X6lyx3RndP0vtUCLMsNbE/pmOCwDh6sxQTvTZ4=";
        assert_eq!(encode_std_base64(&CATALOG_PUBLIC_KEY), WANT_B64);
        let key = VerifyingKey::from_bytes(&CATALOG_PUBLIC_KEY).expect("valid pinned Ed25519 key");
        assert!(
            !key.is_weak(),
            "pinned catalog public key must not be small-order"
        );
        // Production key rejects a bogus signature.
        assert!(!verify_catalog(b"{\"dicts\":[]}".to_vec(), vec![0u8; 64]));
    }

    #[test]
    fn ed25519_verify_valid_invalid_tampered_and_wrong_length() {
        let seed: [u8; 32] = [
            0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee,
            0xff, 0x00, 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xa0, 0xb0, 0xc0,
            0xd0, 0xe0, 0xf0, 0x01,
        ];
        let signing_key = SigningKey::from_bytes(&seed);
        let pub_bytes = signing_key.verifying_key().to_bytes();

        let catalog = br#"{"version":1,"dicts":[{"id":"ja-ipadic"}]}"#;
        let valid_sig = signing_key.sign(catalog).to_bytes();

        // 1. Valid signature
        assert!(verify_with_key(&pub_bytes, catalog, &valid_sig));

        // 2. Invalid signature (single bit flipped in signature)
        let mut bad_sig = valid_sig;
        bad_sig[0] ^= 0x01;
        assert!(!verify_with_key(&pub_bytes, catalog, &bad_sig));

        // 3. Signature signed by a different key
        let other_key = SigningKey::from_bytes(&[0x42; 32]);
        let other_sig = other_key.sign(catalog).to_bytes();
        assert!(!verify_with_key(&pub_bytes, catalog, &other_sig));

        // 4. Catalog modified by a single byte
        let mut tampered = catalog.to_vec();
        tampered[10] ^= 0x01;
        assert!(!verify_with_key(&pub_bytes, &tampered, &valid_sig));

        // 5. Wrong signature lengths (empty, short 63 bytes, long 65 bytes)
        assert!(!verify_with_key(&pub_bytes, catalog, &[]));
        assert!(!verify_with_key(&pub_bytes, catalog, &valid_sig[..63]));
        let mut too_long = valid_sig.to_vec();
        too_long.push(0);
        assert!(!verify_with_key(&pub_bytes, catalog, &too_long));
    }

    #[test]
    fn ed25519_verify_strict_rejects_non_canonical_and_small_order_signatures() {
        let msg = br#"{"version":1,"dicts":[]}"#;

        // 1. Non-canonical public key encoding of the low-order identity point
        //    (y = p + 1 = 2^255 - 18, reduced mod p to y = 1) paired with
        //    small-order R = identity and S = 0. Non-strict `Verifier::verify`
        //    accepts this vector (cf. ed25519-dalek validation_criteria:
        //    NonCanonicalA + LowOrderA + LowOrderR), whereas `verify_strict`
        //    must reject it.
        let mut non_canonical_identity_key = [0xffu8; 32];
        non_canonical_identity_key[0] = 0xee;
        non_canonical_identity_key[31] = 0x7f;

        let mut small_order_sig = [0u8; 64];
        small_order_sig[0] = 0x01; // R = compressed identity point, S = 0

        let vk = VerifyingKey::from_bytes(&non_canonical_identity_key)
            .expect("ZIP-215 decompression accepts non-canonical identity");
        let sig = Signature::from_bytes(&small_order_sig);
        assert!(vk.is_weak());
        assert!(
            vk.verify(msg, &sig).is_ok(),
            "non-strict verify accepts the low-order/non-canonical vector"
        );
        assert!(
            !verify_with_key(&non_canonical_identity_key, msg, &small_order_sig),
            "verify_strict must reject low-order/non-canonical signature"
        );

        // 2. Non-canonical scalar S' = S + L (S >= L, malleable scalar) on an
        //    otherwise valid signature must be rejected.
        let signing_key = SigningKey::from_bytes(&[0x37; 32]);
        let pub_bytes = signing_key.verifying_key().to_bytes();
        let valid_sig = signing_key.sign(msg).to_bytes();
        assert!(verify_with_key(&pub_bytes, msg, &valid_sig));

        // Ed25519 subgroup order L = 2^252 + 27742317777372353535851937790883648493 (LE).
        const ORDER_L: [u8; 32] = [
            0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9,
            0xde, 0x14, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x10,
        ];
        let mut non_canonical_s_sig = valid_sig;
        let mut carry = 0u16;
        for i in 0..32 {
            let sum = u16::from(non_canonical_s_sig[32 + i]) + u16::from(ORDER_L[i]) + carry;
            non_canonical_s_sig[32 + i] = (sum & 0xff) as u8;
            carry = sum >> 8;
        }
        assert_eq!(carry, 0, "S + L fits in 256 bits since S < L < 2^253");
        assert!(
            !verify_with_key(&pub_bytes, msg, &non_canonical_s_sig),
            "non-canonical S >= L must be rejected"
        );
    }

    fn encode_std_base64(bytes: &[u8]) -> String {
        const TABLE: &[u8; 64] =
            b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        let mut out = String::new();
        for chunk in bytes.chunks(3) {
            let b0 = u32::from(chunk[0]);
            let b1 = chunk.get(1).copied().map_or(0, u32::from);
            let b2 = chunk.get(2).copied().map_or(0, u32::from);
            let triple = (b0 << 16) | (b1 << 8) | b2;
            out.push(TABLE[((triple >> 18) & 0x3f) as usize] as char);
            out.push(TABLE[((triple >> 12) & 0x3f) as usize] as char);
            if chunk.len() > 1 {
                out.push(TABLE[((triple >> 6) & 0x3f) as usize] as char);
            } else {
                out.push('=');
            }
            if chunk.len() > 2 {
                out.push(TABLE[(triple & 0x3f) as usize] as char);
            } else {
                out.push('=');
            }
        }
        out
    }
}
