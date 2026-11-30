import '../../media/domain/library_keys.dart';

/// Which ReplayGain tag the user wants applied.
enum ReplayGainMode {
  off,
  track,
  album,

  /// Album gain inside a run of tracks of one album, track gain otherwise.
  auto,
}

/// Preamp choices offered in the picker, dB.
const List<double> replayGainPreampPresets = [-6, -3, 0, 3, 6];

/// [db] moved to the nearest preset; a non-finite value is 0.
double snapReplayGainPreamp(double db) {
  if (!db.isFinite) return 0;
  return replayGainPreampPresets.reduce(
    (best, p) => (p - db).abs() < (best - db).abs() ? p : best,
  );
}

/// Label of a preamp: `+3 dB`, `0 dB`, `−3 dB` (U+2212 minus).
String formatDb(double db) {
  final n = db.round();
  if (n > 0) return '+$n dB';
  if (n < 0) return '−${-n} dB';
  return '0 dB';
}

/// [db] as mpv wants it: two decimals, never `-0.00`.
String _mpvDb(double db) {
  final text = db.toStringAsFixed(2);
  return text == '-0.00' ? '0.00' : text;
}

/// What the engine is told about ReplayGain: the three mpv options.
class ReplayGainOptions {
  const ReplayGainOptions({
    required this.mode,
    required this.preampDb,
    required this.clip,
  });

  /// What a fresh mpv does (`replaygain=no`, `replaygain-preamp=0`,
  /// `replaygain-clip=no`), so applying it changes nothing.
  static const engineDefault = ReplayGainOptions(
    mode: 'no',
    preampDb: 0,
    clip: 'no',
  );

  /// mpv `replaygain`: `no`, `track` or `album`.
  final String mode;
  final double preampDb;

  /// mpv `replaygain-clip`: `yes` lets a boosted peak clip, `no` lowers the
  /// gain instead.
  final String clip;

  /// The mpv properties in the order to set them. The mode goes last: each of
  /// the three recomputes the gain of the playing file at once, and this order
  /// never passes through the new mode with the old preamp.
  List<(String, String)> get mpvPairs => [
    ('replaygain-preamp', _mpvDb(preampDb)),
    ('replaygain-clip', clip),
    ('replaygain', mode),
  ];

  @override
  bool operator ==(Object other) =>
      other is ReplayGainOptions &&
      other.mode == mode &&
      other.preampDb == preampDb &&
      other.clip == clip;

  @override
  int get hashCode => Object.hash(mode, preampDb, clip);

  @override
  String toString() => 'ReplayGainOptions($mode, $preampDb, clip $clip)';
}

/// The engine options for the settings. [albumRun] only matters for
/// [ReplayGainMode.auto]. Mode off is always [ReplayGainOptions.engineDefault],
/// so default-like settings send nothing to the engine.
ReplayGainOptions replayGainOptionsFor(
  ReplayGainMode mode,
  double preampDb,
  bool preventClipping, {
  required bool albumRun,
}) {
  final String mpvMode = switch (mode) {
    ReplayGainMode.off => 'no',
    ReplayGainMode.track => 'track',
    ReplayGainMode.album => 'album',
    ReplayGainMode.auto => albumRun ? 'album' : 'track',
  };
  if (mpvMode == 'no') return ReplayGainOptions.engineDefault;
  return ReplayGainOptions(
    mode: mpvMode,
    preampDb: preampDb.isFinite ? preampDb : 0,
    clip: preventClipping ? 'no' : 'yes',
  );
}

/// Whether the [current] track is part of a run of one album: it has a key
/// equal to the key of a neighbour. A missing key never makes a run.
bool isAlbumRun(AlbumKey? current, AlbumKey? previous, AlbumKey? next) {
  if (current == null) return false;
  return previous == current || next == current;
}
