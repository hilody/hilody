//! Decodes a whole audio stream with symphonia into waveform levels.
//!
//! The file is untrusted: the limits in [`super::limits`] bound its sample
//! rate, channels, length and packet errors, and memory does not depend on the
//! length (see [`super::levels::LevelAccumulator`]).

use std::io::{ErrorKind, Read, Seek, SeekFrom};
use std::sync::OnceLock;

use symphonia::core::codecs::audio::{AudioDecoder, AudioDecoderOptions};
use symphonia::core::errors::Error;
use symphonia::core::formats::probe::{Hint, Probe};
use symphonia::core::formats::{FormatOptions, FormatReader};
use symphonia::core::io::{MediaSource, MediaSourceStream};
use symphonia::core::meta::MetadataOptions;
use symphonia::core::units::TimeBase;
use symphonia::default::formats::{
    AdtsReader, FlacReader, IsoMp4Reader, MpaReader, OggReader, WavReader,
};

use crate::tags::id3_recovery::prefix::{audio_start, id3_prefixes};
use crate::tags::id3_recovery::views::OffsetView;
use crate::{Cancel, MediaError};

use super::limits::{check_shape, refuse_undecodable, ErrorBudget, Streaming};

/// What decoding one stream gave.
#[derive(Debug, PartialEq, Eq)]
pub struct Decoded {
    pub levels: Vec<u8>,
    pub frames: u64,
    pub sample_rate: u32,
}

/// Decodes `source` to levels. `ext_hint` (a file extension without the dot)
/// helps the probe and refuses formats this build cannot decode. `cancel` is
/// checked before every packet.
pub fn decode_levels(
    source: Box<dyn MediaSource>,
    ext_hint: Option<&str>,
    cancel: &Cancel,
) -> Result<Decoded, MediaError> {
    let mut state = Streaming::new();
    decode_stream(source, ext_hint, cancel, |rate, channels, samples, _| {
        state.push(rate, channels, samples)
    })?;
    let (levels, frames, sample_rate) = state.finish()?;
    Ok(Decoded {
        levels,
        frames,
        sample_rate,
    })
}

/// Decodes every packet of `source` and hands each buffer to `on_buffer` as
/// `(sample rate, channels, interleaved samples, at)`, where `at` is the sample
/// frame the container puts the buffer at, counted from the first packet; it
/// is past the frames handed over so far when packets were lost. It comes from
/// the file: check it before spending anything on it. The refusals, the error
/// budget and cancellation are the same for every caller; the shape and length
/// of what comes out are the caller's to check.
pub(crate) fn decode_stream(
    mut source: Box<dyn MediaSource>,
    ext_hint: Option<&str>,
    cancel: &Cancel,
    mut on_buffer: impl FnMut(u32, usize, &[f32], u64) -> Result<(), MediaError>,
) -> Result<(), MediaError> {
    cancel.check()?;
    // Compressed formats the probe would take for MP3 are refused up front.
    let mut magic = [0u8; 4];
    let read_magic = source.read_exact(&mut magic).is_ok();
    refuse_undecodable(ext_hint, if read_magic { &magic } else { &[0; 4] })?;
    source.seek(SeekFrom::Start(0))?;
    if read_magic && magic.starts_with(b"ID3") {
        source = skip_id3(source)?;
    }
    cancel.check()?;

    let stream = MediaSourceStream::new(source, Default::default());
    let mut hint = Hint::new();
    if let Some(ext) = ext_hint {
        hint.with_extension(ext);
    }
    let mut format = probe()
        .probe(
            &hint,
            stream,
            FormatOptions::default(),
            MetadataOptions::default(),
        )
        .map_err(map_error)?;
    let (mut decoder, mut track_id) = open_decoder(format.as_ref())?;

    let mut budget = ErrorBudget::default();
    let mut samples: Vec<f32> = Vec::new();
    // `at` of a buffer is `base` plus its time since `origin`; `end` is the
    // frame after the last buffer.
    let (mut origin, mut base, mut end) = (None, 0u64, 0u64);
    let mut time_base = time_base_of(format.as_ref(), track_id);
    loop {
        cancel.check()?;
        let packet = match format.next_packet() {
            Ok(Some(packet)) => packet,
            Ok(None) => break,
            Err(Error::ResetRequired) => {
                budget.reset()?;
                (decoder, track_id) = open_decoder(format.as_ref())?;
                // The next stream of a chain restarts its timestamps.
                time_base = time_base_of(format.as_ref(), track_id);
                (origin, base) = (None, end);
                continue;
            }
            // A truncated file plays up to where it ends.
            Err(Error::IoError(e)) if e.kind() == ErrorKind::UnexpectedEof => break,
            Err(e) => return Err(map_error(e)),
        };
        if packet.track_id != track_id {
            continue;
        }
        // The first frame kept of this packet, in ticks.
        let ts = i128::from(packet.pts.get()) + i128::from(packet.trim_start.get());
        match decoder.decode(&packet) {
            Ok(buffer) => {
                budget.packet_decoded();
                let spec = buffer.spec();
                buffer.copy_to_vec_interleaved(&mut samples);
                let (rate, channels) = (spec.rate(), spec.channels().count());
                // A packet trimmed to nothing (encoder delay) does not mark
                // the start of the stream.
                let ticks = if samples.is_empty() {
                    0
                } else {
                    ts - *origin.get_or_insert(ts)
                };
                let at = time_base.map_or(end, |t| base.saturating_add(frames_in(ticks, t, rate)));
                end = end
                    .max(at)
                    .saturating_add((samples.len() / channels.max(1)) as u64);
                on_buffer(rate, channels, &samples, at)?;
            }
            Err(Error::DecodeError(_) | Error::IoError(_)) => {
                budget.packet_failed()?;
                // A lost first packet still marks the start.
                if packet.trim_start.get() == 0 {
                    origin.get_or_insert(ts);
                }
            }
            Err(e) => return Err(map_error(e)),
        }
    }
    Ok(())
}

/// `source` from where the ID3v2 tags at its start end, or from its start
/// when they are of no known version. Their headers alone are read: nothing
/// here wants their frames, and a tag may declare 256 MiB.
fn skip_id3(mut source: Box<dyn MediaSource>) -> Result<Box<dyn MediaSource>, MediaError> {
    let prefixes = id3_prefixes(&mut source)?;
    if prefixes.is_empty() {
        source.seek(SeekFrom::Start(0))?;
        return Ok(source);
    }
    let at = audio_start(&prefixes).ok_or_else(|| MediaError::Corrupt("truncated file".into()))?;
    Ok(Box::new(OffsetView::new(source, at)?))
}

/// The containers of this build and no metadata reader: symphonia's ID3v2
/// reader keeps every frame of every tag it meets, without a limit and without
/// looking at `cancel`. Register here whatever format is enabled in
/// `Cargo.toml`, in the order of `register_enabled_formats`.
fn probe() -> &'static Probe {
    static PROBE: OnceLock<Probe> = OnceLock::new();
    PROBE.get_or_init(|| {
        let mut probe = Probe::default();
        probe.register_format::<AdtsReader<'_>>();
        probe.register_format::<FlacReader<'_>>();
        probe.register_format::<IsoMp4Reader<'_>>();
        probe.register_format::<MpaReader<'_>>();
        probe.register_format::<WavReader<'_>>();
        probe.register_format::<OggReader<'_>>();
        probe
    })
}

fn time_base_of(format: &dyn FormatReader, track_id: u32) -> Option<TimeBase> {
    format
        .tracks()
        .iter()
        .find(|t| t.id == track_id)
        .and_then(|t| t.time_base)
}

/// Sample frames at `rate` in `ticks` of `time_base`; 0 for negative ticks,
/// `u64::MAX` when it does not fit.
fn frames_in(ticks: i128, time_base: TimeBase, rate: u32) -> u64 {
    let Ok(ticks) = u128::try_from(ticks) else {
        return 0;
    };
    ticks
        .checked_mul(u128::from(time_base.numer.get()) * u128::from(rate))
        .map(|n| n / u128::from(time_base.denom.get()))
        .and_then(|n| u64::try_from(n).ok())
        .unwrap_or(u64::MAX)
}

/// A decoder for the first audio track that has one, and its id. The shape a
/// container states is checked before any decoding starts; a track that is
/// refused is skipped, and its reason is kept in case no other track works.
fn open_decoder(format: &dyn FormatReader) -> Result<(Box<dyn AudioDecoder>, u32), MediaError> {
    let mut refused = MediaError::Unsupported;
    for track in format.tracks() {
        let Some(params) = track.codec_params.as_ref().and_then(|p| p.audio()) else {
            continue;
        };
        let declared = match (params.sample_rate, params.channels.as_ref()) {
            (Some(rate), Some(channels)) => check_shape(rate, channels.count()),
            (Some(rate), None) => check_shape(rate, 1),
            _ => Ok(()),
        };
        let made = declared.and_then(|()| {
            symphonia::default::get_codecs()
                .make_audio_decoder(params, &AudioDecoderOptions::default())
                .map_err(map_error)
        });
        match made {
            Ok(decoder) => return Ok((decoder, track.id)),
            Err(e) if refused == MediaError::Unsupported => refused = e,
            Err(_) => {}
        }
    }
    Err(refused)
}

/// Maps a symphonia error to the error the cache and the caller act on.
fn map_error(error: Error) -> MediaError {
    match error {
        Error::Unsupported(_) => MediaError::Unsupported,
        Error::IoError(e) if e.kind() == ErrorKind::UnexpectedEof => {
            MediaError::Corrupt("truncated file".into())
        }
        Error::IoError(e) => MediaError::Io(e.kind()),
        Error::DecodeError(reason) | Error::LimitError(reason) => {
            MediaError::Corrupt(reason.to_string())
        }
        // `Error` is non-exhaustive: anything new is a stream we cannot read.
        _ => MediaError::Corrupt("unreadable stream".into()),
    }
}
