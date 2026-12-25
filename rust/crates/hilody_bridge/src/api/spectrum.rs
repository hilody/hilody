//! Dart API for the spectrum of a track.
//!
//! One job per track, like [`crate::api::waveform`]: Dart makes a
//! [`SpectrumJob`], passes it to [`track_spectrum`] and may call `cancel()` at
//! any time. The decode runs on the spectrum pool, never the waveform one.

use std::path::Path;
use std::time::Duration;

use flutter_rust_bridge::frb;
use hilody_media::spectrum::{compute, Spectrum};
use hilody_media::Cancel;

use crate::error::NativeError;
use crate::guard::guarded;
use crate::pools;
use crate::source::{open_source, Source};

/// Longest a decode may run, whatever Dart does.
const DECODE_DEADLINE: Duration = Duration::from_secs(60);

/// Handle that cancels one [`track_spectrum`] call. Opaque to Dart.
#[frb(opaque)]
pub struct SpectrumJob {
    cancel: Cancel,
}

impl SpectrumJob {
    #[frb(sync)]
    pub fn new() -> SpectrumJob {
        SpectrumJob {
            cancel: Cancel::new(),
        }
    }

    /// Stops the decode at its next packet. Safe to call before, during or
    /// after the decode, and more than once.
    #[frb(sync)]
    pub fn cancel(&self) {
        self.cancel.cancel();
    }
}

#[frb(ignore)]
impl Default for SpectrumJob {
    fn default() -> Self {
        Self::new()
    }
}

/// Band levels of one track; the layout is in `hilody_media::spectrum`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpectrumDto {
    /// 30 bytes per frame, 30 frames per second; 0..=255 is -96..0 dBFS.
    pub bands: Vec<u8>,
    pub duration_ms: u32,
}

impl From<Spectrum> for SpectrumDto {
    fn from(s: Spectrum) -> Self {
        SpectrumDto {
            bands: s.bands,
            duration_ms: s.duration_ms,
        }
    }
}

/// Decodes the file at `path` into band levels on the spectrum pool.
///
/// Errors are those of `waveform_levels`; a track over an hour is `TooLarge`.
pub fn track_spectrum(path: String, job: &SpectrumJob) -> Result<SpectrumDto, NativeError> {
    let cancel = job.cancel.with_timeout(DECODE_DEADLINE);
    run_on_pool(move || decode_path(&path, &cancel))
}

/// Runs `work` on the spectrum pool; a panic in it becomes `Panic`.
fn run_on_pool<T: Send>(
    work: impl FnOnce() -> Result<T, NativeError> + Send,
) -> Result<T, NativeError> {
    pools::spectrum().install(|| guarded(work))
}

fn decode_path(path: &str, cancel: &Cancel) -> Result<SpectrumDto, NativeError> {
    // A job cancelled while it waited for the pool never opens the file.
    cancel.check()?;
    let file = open_source(&Source::Path(path.to_string()))?;
    let ext = Path::new(path).extension().and_then(|e| e.to_str());
    Ok(compute(Box::new(file), ext, cancel)?.into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::error::NativeErrorKind;

    #[test]
    fn a_cancelled_job_never_opens_the_file() {
        let job = SpectrumJob::new();
        job.cancel();
        let err = track_spectrum("/nonexistent/hilody/none.flac".into(), &job).unwrap_err();
        assert_eq!(err.kind, NativeErrorKind::Cancelled);
        assert!(err.transient);
    }

    #[test]
    fn a_panic_on_the_pool_is_a_panic_error() {
        let err = run_on_pool(|| -> Result<(), NativeError> { panic!("decoder bug") }).unwrap_err();
        assert_eq!(err.kind, NativeErrorKind::Panic);
    }

    #[test]
    fn a_job_does_not_run_on_the_waveform_thread() {
        // Holding the only waveform thread must not hold a spectrum job back.
        let (release, held) = std::sync::mpsc::channel::<()>();
        pools::waveform().spawn(move || {
            let _ = held.recv_timeout(Duration::from_secs(5));
        });
        let started = std::time::Instant::now();
        let err = track_spectrum("/nonexistent/hilody/none.flac".into(), &SpectrumJob::new())
            .unwrap_err();
        let waited = started.elapsed();
        release.send(()).expect("release the waveform thread");
        assert_eq!(err.kind, NativeErrorKind::NotFound);
        assert!(waited < Duration::from_secs(4), "{waited:?}");
    }
}
