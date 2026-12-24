//! Loudness per frequency band over time, for bars that move with the music.
//!
//! [`compute`] decodes a whole track with the same packet loop as the waveform
//! and gives [`FRAMES_PER_SECOND`] frames of [`BAND_COUNT`] bytes each. Band
//! `i` is a third of an octave around `31.25 * 2^((i - 1) / 3)` Hz, so bands
//! `3k`, `3k + 1`, `3k + 2` surround the k-th band of a 10-band equalizer.
//! A byte maps [`FLOOR_DB`]..0 dBFS to 0..=255. A full-scale sine is 0 dBFS
//! from about 1 kHz up; lower, where a band is narrower than a bin, it reads a
//! few dB less.

mod bands;

use symphonia::core::io::MediaSource;

pub use bands::SpectrumAccumulator;

use crate::waveform::decode::decode_stream;
use crate::{Cancel, MediaError};

/// Bands per frame.
pub const BAND_COUNT: usize = 30;
/// Frames per second; frame `n` is centred on `n / FRAMES_PER_SECOND` s.
pub const FRAMES_PER_SECOND: u64 = 30;
/// The level a zero byte stands for.
pub const FLOOR_DB: f64 = -96.0;
/// Longest track that gets a spectrum: an hour is 3.2 MB.
pub const MAX_SECONDS: u64 = 60 * 60;

/// The spectrum of one track.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Spectrum {
    /// [`BAND_COUNT`] bytes per frame, frame after frame.
    pub bands: Vec<u8>,
    /// Decoded length in milliseconds.
    pub duration_ms: u32,
}

/// Decodes `source` and returns its spectrum; `TooLarge` over [`MAX_SECONDS`].
/// `ext_hint` and `cancel` work as in [`crate::waveform::compute`].
pub fn compute(
    source: Box<dyn MediaSource>,
    ext_hint: Option<&str>,
    cancel: &Cancel,
) -> Result<Spectrum, MediaError> {
    let mut state = SpectrumAccumulator::new();
    decode_stream(source, ext_hint, cancel, |rate, channels, samples, at| {
        state.fill_to(rate, channels, at, cancel)?;
        state.push(rate, channels, samples)
    })?;
    state.finish()
}

#[cfg(test)]
mod tests {
    use std::io::Cursor;

    use super::*;

    #[test]
    fn an_intact_file_gets_no_silence_filled_in() {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/waveform_fixtures");
        let mut checked = 0;
        for entry in std::fs::read_dir(dir).expect("fixtures") {
            let bytes = std::fs::read(entry.expect("entry").path()).expect("read");
            let source = || Box::new(Cursor::new(bytes.clone()));
            let mut plain = SpectrumAccumulator::new();
            let decoded = decode_stream(source(), None, &Cancel::new(), |r, c, s, _| {
                plain.push(r, c, s)
            });
            if decoded.is_err() {
                continue;
            }
            assert_eq!(compute(source(), None, &Cancel::new()), plain.finish());
            checked += 1;
        }
        assert!(checked >= 6, "{checked}");
    }

    #[test]
    fn a_chained_stream_is_placed_after_the_one_before() {
        let one = include_bytes!("../../tests/waveform_fixtures/tone.ogg");
        let chain = Box::new(Cursor::new([&one[..], one].concat()));
        let (mut pushed, mut off) = (0u64, 0u64);
        decode_stream(chain, None, &Cancel::new(), |_, channels, samples, at| {
            if !samples.is_empty() {
                off = off.max(at.abs_diff(pushed));
            }
            pushed += (samples.len() / channels) as u64;
            Ok(())
        })
        .expect("chain");
        assert!(pushed > 24_000 && off <= 160, "{pushed} {off}");
    }
}
