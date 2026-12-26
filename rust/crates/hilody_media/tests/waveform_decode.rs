//! Decoding: one test per codec of the build, refusals before probing, limits
//! and cancellation.
//!
//! The fixtures in `waveform_fixtures/` are 1 s mono clips at 16 kHz: silence
//! for the first half, then a 440 Hz sine at half amplitude. Made with
//! `ffmpeg -f lavfi -i "aevalsrc='if(lt(t,0.5),0,0.5*sin(2*PI*440*t))':s=16000:d=1"
//! -ac 1 -map_metadata -1 -flags:a +bitexact -fflags +bitexact tone.<ext>` and
//! the codec flags `-c:a libmp3lame|flac|libvorbis|aac|alac|libopus`.
//! `tone.flac.m4a` and `tone.opus.m4a` (the first 0.3 s, `-f mp4`) are only for
//! the codec names in `tags_read.rs`.

mod waveform_support;

use std::io::Cursor;
use std::sync::atomic::Ordering;
use std::time::Duration;

use hilody_media::waveform::limits::{
    ErrorBudget, Streaming, MAX_CONSECUTIVE_ERRORS, MAX_TOTAL_ERRORS,
};
use hilody_media::waveform::{compute, Waveform};
use hilody_media::{Cancel, MediaError};
use waveform_support::{compute_bytes, fixture, sine, wav, Probe};

/// (AAC keeps its encoder delay, so up to 15% more than the clip.)
/// The silent half stays near zero and the sine half near full scale.
fn assert_tone(w: &Waveform) {
    assert!(
        (95..=115).contains(&w.levels.len()),
        "levels: {}",
        w.levels.len()
    );
    assert!(
        (950..=1150).contains(&w.duration_ms),
        "duration: {} ms",
        w.duration_ms
    );
    let n = w.levels.len();
    let (silent, loud) = (&w.levels[3..n / 2 - 8], &w.levels[n / 2 + 8..n - 8]);
    assert!(silent.iter().all(|&l| l <= 40), "silent half: {silent:?}");
    assert!(loud.iter().all(|&l| l >= 200), "loud half: {loud:?}");
}

#[test]
fn mp3_decodes() {
    assert_tone(&compute_bytes(fixture("tone.mp3"), Some("mp3")).expect("mp3"));
}

#[test]
fn flac_decodes() {
    assert_tone(&compute_bytes(fixture("tone.flac"), Some("flac")).expect("flac"));
}

#[test]
fn ogg_vorbis_decodes() {
    assert_tone(&compute_bytes(fixture("tone.ogg"), Some("ogg")).expect("ogg"));
}

#[test]
fn aac_in_mp4_decodes() {
    assert_tone(&compute_bytes(fixture("tone.aac.m4a"), Some("m4a")).expect("aac"));
}

#[test]
fn alac_in_mp4_decodes() {
    assert_tone(&compute_bytes(fixture("tone.alac.m4a"), Some("m4a")).expect("alac"));
}

#[test]
fn wav_decodes() {
    let mut samples = vec![0.0; 8000];
    samples.extend(sine(16_000, 0.5, 0.5, 1));
    let bytes = wav(16_000, 1, &samples);
    assert_tone(&compute_bytes(bytes, Some("wav")).expect("wav"));
}

/// An ID3v2.3 tag holding one picture of `picture` bytes.
fn id3_with_cover(picture: usize) -> Vec<u8> {
    let mut frame = b"\x00image/jpeg\x00\x03\x00".to_vec();
    frame.resize(frame.len() + picture, 0);
    let size = 10 + frame.len();
    let mut tag = b"ID3\x03\x00\x00".to_vec();
    tag.extend([21, 14, 7, 0].map(|shift| ((size >> shift) & 0x7f) as u8));
    tag.extend(b"APIC");
    tag.extend((frame.len() as u32).to_be_bytes());
    tag.extend([0, 0]);
    tag.extend(frame);
    tag
}

const COVER_BYTES: usize = 8 * 1024 * 1024;

/// The result of decoding `bytes` and the `read` calls it took.
fn compute_counting(bytes: Vec<u8>, ext: &str) -> (Result<Waveform, MediaError>, usize) {
    let (source, reads) = Probe::new(Cursor::new(bytes), |_| {});
    let result = compute(Box::new(source), Some(ext), &Cancel::new());
    (result, reads.load(Ordering::SeqCst))
}

#[test]
fn a_large_leading_tag_is_skipped_not_read() {
    // The m4a keeps its index at the end, so its reader has to seek.
    for (name, ext) in [
        ("tone.mp3", "mp3"),
        ("tone.flac", "flac"),
        ("tone.aac.m4a", "m4a"),
    ] {
        let mut bytes = id3_with_cover(COVER_BYTES);
        bytes.extend(fixture(name));
        let (result, reads) = compute_counting(bytes, ext);
        assert_tone(&result.expect(name));
        // Reading the 8 MiB would take hundreds.
        assert!(reads < 40, "{name}: {reads} reads");
    }
}

#[test]
fn a_tag_that_is_not_at_the_start_is_never_parsed() {
    let mut bytes = vec![0];
    bytes.extend(id3_with_cover(COVER_BYTES));
    bytes.extend(fixture("tone.mp3"));
    let (result, reads) = compute_counting(bytes, "mp3");
    assert_eq!(result, Err(MediaError::Unsupported));
    // The probe gives up after its 1 MiB.
    assert!(reads < 80, "{reads} reads");
}

#[test]
fn a_tag_longer_than_the_file_is_corrupt() {
    let mut bytes = id3_with_cover(COVER_BYTES);
    bytes.truncate(4096);
    let result = compute_bytes(bytes, Some("mp3"));
    assert!(matches!(result, Err(MediaError::Corrupt(_))), "{result:?}");
}

#[test]
fn a_wrong_extension_is_probed_by_content() {
    assert_tone(&compute_bytes(fixture("tone.flac"), Some("mp3")).expect("flac as mp3"));
    assert_tone(&compute_bytes(fixture("tone.flac"), None).expect("flac without hint"));
}

#[test]
fn unsupported_extensions_are_refused_before_any_probing() {
    for ext in ["ape", "wv", "dsf", "dff", "aif", "AIFF", "opus"] {
        let (source, reads) = Probe::new(Cursor::new(fixture("tone.mp3")), |_| {});
        let result = compute(Box::new(source), Some(ext), &Cancel::new());
        assert_eq!(result, Err(MediaError::Unsupported), "{ext}");
        // Only the four magic bytes were read, not a probe's first buffer.
        assert_eq!(reads.load(Ordering::SeqCst), 1, "{ext}");
    }
}

#[test]
fn unsupported_magic_is_refused_whatever_the_name() {
    for magic in [b"MAC ", b"wvpk", b"DSD ", b"FRM8", b"FORM"] {
        let mut bytes = magic.to_vec();
        bytes.extend(fixture("tone.mp3"));
        assert_eq!(
            compute_bytes(bytes, Some("mp3")),
            Err(MediaError::Unsupported)
        );
    }
}

#[test]
fn opus_under_another_name_has_no_decoder() {
    assert_eq!(
        compute_bytes(fixture("tone.opus"), Some("ogg")),
        Err(MediaError::Unsupported)
    );
}

#[test]
fn garbage_is_an_error_not_a_waveform() {
    let noise: Vec<u8> = (0..4096u32)
        .map(|n| (n.wrapping_mul(2_654_435_761) >> 13) as u8)
        .collect();
    let result = compute_bytes(noise, Some("mp3"));
    assert!(
        matches!(
            result,
            Err(MediaError::Unsupported | MediaError::Corrupt(_))
        ),
        "{result:?}"
    );
    assert_eq!(
        compute_bytes(Vec::new(), Some("flac")).map_err(|e| e.is_transient()),
        Err(false)
    );
}

#[test]
fn a_truncated_file_gives_the_levels_up_to_its_end() {
    let mut bytes = fixture("tone.flac");
    bytes.truncate(bytes.len() * 6 / 10);
    let w = compute_bytes(bytes, Some("flac")).expect("truncated flac");
    assert!(!w.levels.is_empty());
    assert!(w.duration_ms < 900, "{} ms", w.duration_ms);
}

#[test]
fn a_sample_rate_outside_the_limits_is_corrupt() {
    for rate in [4_000, 1_000_000] {
        let bytes = wav(rate, 1, &sine(rate.min(48_000), 0.1, 0.5, 1));
        let result = compute_bytes(bytes, Some("wav"));
        assert!(
            matches!(result, Err(MediaError::Corrupt(_))),
            "{rate}: {result:?}"
        );
    }
}

#[test]
fn over_the_duration_limit_is_too_large() {
    let mut state = Streaming::with_max_seconds(1);
    let two_seconds = sine(8000, 2.0, 0.5, 1);
    assert_eq!(state.push(8000, 1, &two_seconds), Err(MediaError::TooLarge));
}

#[test]
fn a_stream_that_changes_shape_is_corrupt() {
    let mut state = Streaming::new();
    state
        .push(8000, 1, &sine(8000, 0.1, 0.5, 1))
        .expect("first");
    assert!(matches!(
        state.push(16_000, 1, &sine(16_000, 0.1, 0.5, 1)),
        Err(MediaError::Corrupt(_))
    ));
}

#[test]
fn packet_errors_have_a_budget() {
    let mut budget = ErrorBudget::default();
    for _ in 0..MAX_CONSECUTIVE_ERRORS {
        budget.packet_failed().expect("within the run limit");
    }
    assert!(matches!(
        budget.packet_failed(),
        Err(MediaError::Corrupt(_))
    ));

    // Failures broken up by good packets only hit the total limit.
    let mut spread = ErrorBudget::default();
    for _ in 0..MAX_TOTAL_ERRORS {
        spread.packet_failed().expect("within the total");
        spread.packet_decoded();
    }
    assert!(matches!(
        spread.packet_failed(),
        Err(MediaError::Corrupt(_))
    ));
    assert!(matches!(
        {
            let mut resets = ErrorBudget::default();
            (0..=MAX_TOTAL_ERRORS).try_for_each(|_| resets.reset())
        },
        Err(MediaError::Corrupt(_))
    ));
}

#[test]
fn a_cancelled_token_stops_before_reading() {
    let cancel = Cancel::new();
    cancel.cancel();
    let (source, reads) = Probe::new(Cursor::new(fixture("tone.flac")), |_| {});
    assert_eq!(
        compute(Box::new(source), Some("flac"), &cancel),
        Err(MediaError::Cancelled)
    );
    assert_eq!(reads.load(Ordering::SeqCst), 0);
}

#[test]
fn an_expired_deadline_is_a_timeout() {
    let cancel = Cancel::new().with_timeout(Duration::ZERO);
    let result = compute(
        Box::new(Cursor::new(fixture("tone.flac"))),
        Some("flac"),
        &cancel,
    );
    assert_eq!(result, Err(MediaError::Timeout));
}

#[test]
fn cancelling_mid_decode_stops_at_the_next_packet() {
    // 60 s of 16-bit mono at 8 kHz: about 1 MB, many reads of the stream.
    let bytes = wav(8000, 1, &sine(8000, 60.0, 0.5, 1));
    let cancel = Cancel::new();
    let trigger = cancel.clone();
    let (source, reads) = Probe::new(Cursor::new(bytes), move |n| {
        if n == 4 {
            trigger.cancel();
        }
    });
    let result = compute(Box::new(source), Some("wav"), &cancel);
    assert_eq!(result, Err(MediaError::Cancelled));
    assert!(
        reads.load(Ordering::SeqCst) < 40,
        "{}",
        reads.load(Ordering::SeqCst)
    );
}

/// Manual timing: `HILODY_WAVEFORM_FILE=/path/to/track.flac cargo test
/// --release -- --ignored --nocapture decode_time_of_a_real_file`.
#[test]
#[ignore = "needs a real file in HILODY_WAVEFORM_FILE"]
fn decode_time_of_a_real_file() {
    let Ok(path) = std::env::var("HILODY_WAVEFORM_FILE") else {
        return;
    };
    let ext = std::path::Path::new(&path)
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_owned);
    let file = std::fs::File::open(&path).expect("open file");
    let started = std::time::Instant::now();
    let w = compute(Box::new(file), ext.as_deref(), &Cancel::new()).expect("decode");
    println!(
        "{} levels, {} ms of audio, decoded in {:?}",
        w.levels.len(),
        w.duration_ms,
        started.elapsed()
    );
}

#[test]
fn too_many_damaged_packets_in_a_row_stop_the_decode() {
    let one = fixture("tone.mp3");
    // Past the ID3v2 tag, frame by frame (MPEG-2 layer III, mono, 16 kHz).
    let tag = |i: usize| usize::from(one[i]);
    let mut at = if one.starts_with(b"ID3") {
        10 + (tag(6) << 21 | tag(7) << 14 | tag(8) << 7 | tag(9))
    } else {
        0
    };
    let mut broken = one.clone();
    let mut frames = 0;
    while at + 4 <= one.len() && one[at] == 0xFF {
        const KBPS: [usize; 15] = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
        let len = 72_000 * KBPS[usize::from(one[at + 2] >> 4)] / 16_000
            + usize::from(one[at + 2] >> 1 & 1);
        // The side information, so the header stays and the decoding fails.
        broken[at + 4..(at + 13).min(one.len())].fill(0xFF);
        at += len;
        frames += 1;
    }
    let copies = MAX_CONSECUTIVE_ERRORS as usize / frames + 2;
    let mut bytes = broken.repeat(copies);
    bytes.extend(&one);
    let result = compute_bytes(bytes, Some("mp3"));
    assert!(matches!(result, Err(MediaError::Corrupt(_))), "{result:?}");
}
