import '../../rust/api/spectrum.dart';
import '../domain/spectrum.dart';

/// Starts a native spectrum job for the file at [path]. The only place of the
/// app that talks to the spectrum part of the native library.
SpectrumRun startNativeSpectrum(String path) {
  final job = SpectrumJob();
  final result = trackSpectrum(
    path: path,
    job: job,
  ).then((dto) => Spectrum(dto.bands, dto.durationMs));
  return (result: result, cancel: job.cancel);
}
