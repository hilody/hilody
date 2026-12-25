//! Windowed FFT over a stream of interleaved samples, reduced to bands.

use std::sync::Arc;

use realfft::num_complex::Complex;
use realfft::{RealFftPlanner, RealToComplex};

use crate::waveform::limits::check_shape;
use crate::{Cancel, MediaError};

use super::{Spectrum, BAND_COUNT, FLOOR_DB, FRAMES_PER_SECOND, MAX_SECONDS};

/// Collects the spectrum of a stream of interleaved samples.
#[derive(Default)]
pub struct SpectrumAccumulator {
    stream: Option<Stream>,
    bands: Vec<u8>,
}

struct Stream {
    rate: u32,
    fft: Arc<dyn RealToComplex<f32>>,
    window: Vec<f32>,
    /// Turns a sum of squared bin magnitudes into squared sine amplitude.
    scale: f64,
    /// Edges of each band in bins.
    edges: [(f64, f64); BAND_COUNT],
    /// Samples of each channel from `start` on.
    channels: Vec<Vec<f32>>,
    /// Track position of the first buffered sample; negative before the track,
    /// where the first window reaches and reads zeros.
    start: i64,
    /// Sample frames pushed so far.
    frames: u64,
    /// Index of the next spectrum frame.
    next: u64,
    input: Vec<f32>,
    output: Vec<Complex<f32>>,
    scratch: Vec<Complex<f32>>,
    power: Vec<f64>,
}

/// The power of two nearest to 90 ms of audio.
fn window_len(rate: u32) -> usize {
    let target = f64::from(rate) * 0.09;
    1 << target.log2().round() as u32
}

impl Stream {
    fn new(rate: u32, channels: usize) -> Self {
        let n = window_len(rate);
        let fft = RealFftPlanner::<f32>::new().plan_fft_forward(n);
        let window: Vec<f32> = (0..n)
            .map(|i| 0.5 - 0.5 * (std::f32::consts::TAU * i as f32 / n as f32).cos())
            .collect();
        let energy: f64 = window.iter().map(|&w| f64::from(w) * f64::from(w)).sum();
        let bin_hz = f64::from(rate) / n as f64;
        let top = (n / 2) as f64;
        let edges = std::array::from_fn(|i| {
            let centre = 31.25 * 2f64.powf((i as f64 - 1.0) / 3.0);
            let half = 2f64.powf(1.0 / 6.0);
            // A band above the file's limit ends up empty.
            (
                (centre / half / bin_hz).min(top),
                (centre * half / bin_hz).min(top),
            )
        });
        Self {
            rate,
            input: fft.make_input_vec(),
            output: fft.make_output_vec(),
            scratch: fft.make_scratch_vec(),
            power: vec![0.0; n / 2 + 1],
            fft,
            window,
            scale: 4.0 / (n as f64 * energy),
            edges,
            channels: vec![vec![0.0; n / 2]; channels],
            start: -((n / 2) as i64),
            frames: 0,
            next: 0,
        }
    }

    /// Track position of the first sample of spectrum frame `frame`. From the
    /// exact time, not a rounded hop, so a long track does not drift.
    fn window_start(&self, frame: u64) -> i64 {
        (frame * u64::from(self.rate) / FRAMES_PER_SECOND) as i64 - (self.window.len() / 2) as i64
    }

    /// Appends the frames whose whole window is buffered, then drops the
    /// samples no later window reads.
    fn drain(&mut self, out: &mut Vec<u8>, centre_below: u64) -> Result<(), MediaError> {
        let n = self.window.len();
        let buffered = self.channels.first().map_or(0, Vec::len);
        while self.next * u64::from(self.rate) < centre_below * FRAMES_PER_SECOND {
            let from = (self.window_start(self.next) - self.start) as usize;
            if from + n > buffered {
                break;
            }
            self.frame(from, out)?;
            self.next += 1;
        }
        let done = ((self.window_start(self.next) - self.start) as usize).min(buffered);
        for channel in &mut self.channels {
            channel.drain(..done);
        }
        self.start += done as i64;
        Ok(())
    }

    fn frame(&mut self, from: usize, out: &mut Vec<u8>) -> Result<(), MediaError> {
        self.power.fill(0.0);
        for channel in &self.channels {
            for ((x, &s), &w) in self
                .input
                .iter_mut()
                .zip(&channel[from..])
                .zip(&self.window)
            {
                *x = s * w;
            }
            self.fft
                .process_with_scratch(&mut self.input, &mut self.output, &mut self.scratch)
                .map_err(|_| MediaError::Corrupt("spectrum failed".into()))?;
            // Power, not samples, is mixed: channels in opposite phase stay.
            for (p, c) in self.power.iter_mut().zip(&self.output) {
                *p += f64::from(c.norm_sqr());
            }
        }
        let scale = self.scale / self.channels.len() as f64;
        for &(low, high) in &self.edges {
            // Bin k stands for k - 0.5 ..= k + 0.5 and counts by the share of
            // it inside the band, so a band narrower than a bin is not empty.
            let first = (low + 0.5) as usize;
            let sum: f64 = self
                .power
                .iter()
                .enumerate()
                .skip(first)
                .take_while(|(k, _)| (*k as f64) - 0.5 < high)
                .map(|(k, p)| {
                    let k = k as f64;
                    p * ((k + 0.5).min(high) - (k - 0.5).max(low)).max(0.0)
                })
                .sum();
            let db = 10.0 * (sum * scale).log10();
            // `as` saturates: below the floor (and silence) is 0.
            out.push(((db - FLOOR_DB) / -FLOOR_DB * 255.0).round() as u8);
        }
        Ok(())
    }
}

impl SpectrumAccumulator {
    pub fn new() -> Self {
        Self::default()
    }

    /// Adds interleaved samples of a decoded buffer. A changed rate or channel
    /// count is `Corrupt`; over [`MAX_SECONDS`] is `TooLarge`.
    pub fn push(&mut self, rate: u32, channels: usize, samples: &[f32]) -> Result<(), MediaError> {
        if self.stream.is_none() {
            check_shape(rate, channels)?;
        }
        let stream = self
            .stream
            .get_or_insert_with(|| Stream::new(rate, channels));
        if stream.rate != rate || stream.channels.len() != channels {
            return Err(MediaError::Corrupt(
                "sample rate or channels changed".into(),
            ));
        }
        stream.frames += (samples.len() / channels) as u64;
        if stream.frames > u64::from(rate) * MAX_SECONDS {
            return Err(MediaError::TooLarge);
        }
        for (c, buffer) in stream.channels.iter_mut().enumerate() {
            buffer.extend(samples.chunks_exact(channels).map(|f| f[c]));
        }
        stream.drain(&mut self.bands, stream.frames)
    }

    /// Fills with silence up to sample frame `at`, where the container puts
    /// the next buffer, so a lost packet does not pull the later frames early.
    /// A gap under 10 ms is timestamp rounding and is left alone. `at` comes
    /// from the file: over [`MAX_SECONDS`] is `TooLarge` before any work.
    pub fn fill_to(
        &mut self,
        rate: u32,
        channels: usize,
        at: u64,
        cancel: &Cancel,
    ) -> Result<(), MediaError> {
        let mut done = self.stream.as_ref().map_or(0, |s| s.frames);
        if at <= done.saturating_add(u64::from(rate / 100)) {
            return Ok(());
        }
        check_shape(rate, channels)?;
        if at > u64::from(rate) * MAX_SECONDS {
            return Err(MediaError::TooLarge);
        }
        let silence = vec![0.0; 4096 * channels];
        while done < at {
            cancel.check()?;
            let frames = (at - done).min(4096);
            self.push(rate, channels, &silence[..frames as usize * channels])?;
            done += frames;
        }
        Ok(())
    }

    /// The frames of every instant inside the track; `Corrupt` when nothing
    /// was decoded.
    pub fn finish(mut self) -> Result<Spectrum, MediaError> {
        let Some(mut stream) = self.stream.filter(|s| s.frames > 0) else {
            return Err(MediaError::Corrupt("no audio decoded".into()));
        };
        // The last windows reach past the end and read zeros.
        let padding = stream.window.len();
        for channel in &mut stream.channels {
            channel.resize(channel.len() + padding, 0.0);
        }
        stream.drain(&mut self.bands, stream.frames)?;
        let ms = stream.frames * 1000 / u64::from(stream.rate);
        Ok(Spectrum {
            bands: self.bands,
            duration_ms: u32::try_from(ms).unwrap_or(u32::MAX),
        })
    }
}
