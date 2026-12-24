//! Spectrum of decoded audio: bands, levels, timing, limits, cancellation.

mod waveform_support;

use std::io::Cursor;

use hilody_media::spectrum::{compute, Spectrum, SpectrumAccumulator, BAND_COUNT, MAX_SECONDS};
use hilody_media::{Cancel, MediaError};
use waveform_support::{wav, Probe};

const RATE: u32 = 44_100;
/// Bands of 31.25 Hz, 1 kHz and 16 kHz.
const B31: usize = 1;
const B1K: usize = 16;
const B16K: usize = 28;

fn tone(rate: u32, hz: f64, amplitude: f32, seconds: f64) -> Vec<f32> {
    (0..(seconds * f64::from(rate)) as usize)
        .map(|n| amplitude * (std::f64::consts::TAU * hz * n as f64 / f64::from(rate)).sin() as f32)
        .collect()
}

fn of(rate: u32, channels: usize, samples: &[f32]) -> Spectrum {
    let mut state = SpectrumAccumulator::new();
    state.push(rate, channels, samples).expect("push");
    state.finish().expect("finish")
}

fn frame(s: &Spectrum, n: usize) -> &[u8] {
    &s.bands[n * BAND_COUNT..(n + 1) * BAND_COUNT]
}

fn loudest(bands: &[u8]) -> usize {
    (0..bands.len()).max_by_key(|&i| bands[i]).expect("bands")
}

fn db(byte: u8) -> f64 {
    f64::from(byte) / 255.0 * 96.0 - 96.0
}

#[test]
fn a_1_khz_sine_peaks_in_its_band_at_its_level() {
    let bytes = wav(RATE, 1, &tone(RATE, 1000.0, 0.5, 1.0));
    let s = compute(Box::new(Cursor::new(bytes)), Some("wav"), &Cancel::new()).expect("wav");
    assert_eq!(s.duration_ms, 1000);
    assert_eq!(s.bands.len(), 30 * BAND_COUNT);
    let middle = frame(&s, 15);
    assert_eq!(loudest(middle), B1K);
    // Half of full scale is -6.02 dBFS.
    assert!((db(middle[B1K]) + 6.02).abs() <= 1.0, "{}", db(middle[B1K]));
}

#[test]
fn low_and_high_tones_land_in_their_bands() {
    for rate in [44_100, 48_000, 96_000] {
        for (hz, band) in [(31.25, B31), (16_000.0, B16K)] {
            let s = of(rate, 1, &tone(rate, hz, 0.5, 1.0));
            assert_eq!(loudest(frame(&s, 15)), band, "{hz} Hz at {rate}");
        }
    }
}

#[test]
fn a_band_narrower_than_a_bin_is_not_empty() {
    // Noise-like: one click has the same power in every bin.
    let mut samples = vec![0.0; RATE as usize];
    samples[RATE as usize / 2] = 1.0;
    let s = of(RATE, 1, &samples);
    assert!(frame(&s, 15).iter().all(|&b| b > 0), "{:?}", frame(&s, 15));
}

#[test]
fn channels_in_opposite_phase_do_not_cancel() {
    let mono = tone(RATE, 1000.0, 0.5, 1.0);
    let stereo: Vec<f32> = mono.iter().flat_map(|&s| [s, -s]).collect();
    assert_eq!(
        frame(&of(RATE, 2, &stereo), 15),
        frame(&of(RATE, 1, &mono), 15)
    );
}

/// The frame where a single click is loudest, fed in one-second buffers.
fn click_frame(rate: u32, at_seconds: u64) -> usize {
    let mut state = SpectrumAccumulator::new();
    let silence = vec![0.0; rate as usize];
    for _ in 0..at_seconds {
        state.push(rate, 1, &silence).expect("silence");
    }
    let mut last = silence.clone();
    last[0] = 1.0;
    state.push(rate, 1, &last).expect("click");
    let s = state.finish().expect("finish");
    (0..s.bands.len() / BAND_COUNT)
        .max_by_key(|&n| u32::from(frame(&s, n)[B1K]))
        .expect("frames")
}

#[test]
fn a_click_is_in_the_frame_of_its_time_even_late_in_a_track() {
    let early = click_frame(RATE, 2);
    assert_eq!(early, 60, "2.0 s is the centre of frame 60");
    // 8 kHz has a hop of 266.67 samples: a rounded hop would drift by seconds.
    let late = click_frame(8000, 50 * 60);
    assert!((89_999..=90_001).contains(&late), "{late}");
}

#[test]
fn silence_is_zero() {
    let s = of(RATE, 2, &vec![0.0; RATE as usize * 2]);
    assert_eq!(s.bands.len(), 30 * BAND_COUNT);
    assert!(s.bands.iter().all(|&b| b == 0));
}

#[test]
fn bands_above_the_files_limit_are_zero() {
    // 8 kHz audio ends at 4 kHz; 5 kHz (band 23) and up have nothing.
    let mut samples = vec![0.0; 8000];
    samples[4000] = 1.0;
    let s = of(8000, 1, &samples);
    let middle = frame(&s, 15);
    assert!(middle[20] > 0, "{middle:?}");
    assert!(middle[23..].iter().all(|&b| b == 0), "{middle:?}");
}

#[test]
fn over_an_hour_is_too_large() {
    let mut state = SpectrumAccumulator::new();
    let minute = vec![0.0; 8000 * 60];
    for _ in 0..MAX_SECONDS / 60 {
        state.push(8000, 1, &minute).expect("within an hour");
    }
    assert_eq!(state.push(8000, 1, &[0.0]), Err(MediaError::TooLarge));
}

#[test]
fn a_stream_that_changes_shape_or_is_empty_is_corrupt() {
    let mut state = SpectrumAccumulator::new();
    state.push(8000, 1, &[0.0; 100]).expect("first");
    assert!(matches!(
        state.push(16_000, 1, &[0.0; 100]),
        Err(MediaError::Corrupt(_))
    ));
    assert!(matches!(
        SpectrumAccumulator::new().push(4000, 1, &[0.0]),
        Err(MediaError::Corrupt(_))
    ));
    assert!(matches!(
        SpectrumAccumulator::new().finish(),
        Err(MediaError::Corrupt(_))
    ));
}

#[test]
fn cancelling_mid_decode_stops_at_the_next_packet() {
    let bytes = wav(8000, 1, &tone(8000, 440.0, 0.5, 60.0));
    let cancel = Cancel::new();
    let trigger = cancel.clone();
    let (source, reads) = Probe::new(Cursor::new(bytes), move |n| {
        if n == 4 {
            trigger.cancel();
        }
    });
    let result = compute(Box::new(source), Some("wav"), &cancel);
    assert_eq!(result, Err(MediaError::Cancelled));
    let reads = reads.load(std::sync::atomic::Ordering::SeqCst);
    assert!(reads < 40, "{reads}");
}

/// Manual timing: `HILODY_SPECTRUM_FILE=/path/to/track.flac cargo test
/// --release -p hilody_media --test spectrum -- --ignored --nocapture`.
#[test]
#[ignore = "needs a real file in HILODY_SPECTRUM_FILE"]
fn compute_time_of_a_real_file() {
    let Ok(path) = std::env::var("HILODY_SPECTRUM_FILE") else {
        return;
    };
    let ext = std::path::Path::new(&path)
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_owned);
    let file = std::fs::File::open(&path).expect("open file");
    let started = std::time::Instant::now();
    let s = compute(Box::new(file), ext.as_deref(), &Cancel::new()).expect("decode");
    println!(
        "{} bytes, {} ms of audio, computed in {:?}",
        s.bands.len(),
        s.duration_ms,
        started.elapsed()
    );
}
