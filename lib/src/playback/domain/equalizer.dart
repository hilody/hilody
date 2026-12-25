import 'dart:math' as math;

import 'package:collection/collection.dart';

/// Centre frequencies of the ten bands, Hz, one octave apart.
const List<double> equalizerFrequencies = [
  31.25, 62.5, 125, 250, 500, 1000, 2000, 4000, 8000, 16000, //
];

/// Q of every band (one octave).
const double equalizerQ = 1.4142;

/// A band level goes from minus to plus this many dB.
const double equalizerMaxDb = 12;

/// How far one drag step of a band moves. Stored levels are finer (0.1 dB), so
/// that imported curves keep their values.
const double equalizerStepDb = 0.5;

/// [db] rounded to 0.1 and inside the range; a non-finite value is 0.
double roundEqualizerDb(double db) {
  if (!db.isFinite) return 0;
  return ((db * 10).round() / 10)
      .clamp(-equalizerMaxDb, equalizerMaxDb)
      .toDouble();
}

/// Exactly one level per band; missing bands are 0, extra ones dropped.
List<double> _bands(List<double> gains) => List.unmodifiable([
  for (var i = 0; i < equalizerFrequencies.length; i++)
    i < gains.length ? roundEqualizerDb(gains[i]) : 0.0,
]);

const _sameGains = ListEquality<double>();

/// Built-in presets. The id of one is its [name]; labels are translated by
/// the UI.
enum EqualizerPreset {
  flat([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  bass([6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
  treble([0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
  vocal([-3, -2, -1, 1, 3, 4, 3, 2, 0, -1]),
  pop([-1, 1, 3, 4, 2, 0, -1, -1, 1, 2]),
  rock([5, 4, 2, 0, -1.5, -1, 1, 3, 4, 4.5]),
  edm([5, 4.5, 2, 0, -2, 1, 0, 2, 4, 5]),
  jazz([3, 2, 1, 2, -1.5, -1.5, 0, 1, 2.5, 3]),
  classic([3, 2.5, 2, 1, 0, 0, 0, 1.5, 2.5, 3]),
  night([-6, -5, -3, 0, 1, 2, 2, 1, -2, -4]);

  const EqualizerPreset(this.gains);
  final List<double> gains;
}

/// What the user set on the equalizer. Off and flat by default.
class EqualizerState {
  EqualizerState({
    this.enabled = false,
    List<double> gains = const [],
    this.preset = 'flat',
    this.autoVolume = true,
  }) : gains = _bands(gains);

  final bool enabled;

  /// The level wanted at each of [equalizerFrequencies], dB: the response of
  /// the whole equalizer there, not the gain of one filter.
  final List<double> gains;

  /// Id of the selected preset (built-in or the user's); null once a band was
  /// edited by hand.
  final String? preset;

  /// Lower the level by the peak of the curve so that a boost cannot clip.
  final bool autoVolume;

  /// How much the level is lowered, dB (0 or more).
  double get reductionDb => _reduction(equalizerFilterGains(gains));

  double _reduction(List<double> filterGains) =>
      autoVolume ? equalizerPeakDb(filterGains) : 0;

  /// The mpv `af` value, empty when nothing is to be filtered.
  ///
  /// The whole equalizer is one `lavfi` graph fed with doubles; the level is
  /// lowered inside it by a peaking filter so wide that it is flat.
  String get mpvFilter {
    if (!enabled || gains.every((g) => g == 0)) return '';
    final solved = equalizerFilterGains(gains);
    final cut = _reduction(solved).toStringAsFixed(2);
    final filters = [
      if (cut != '0.00') 'equalizer@pre=f=1000:t=q:w=0.0001:g=-$cut',
      for (var i = 0; i < solved.length; i++)
        if (solved[i] != 0)
          'equalizer@b$i=f=${_number(equalizerFrequencies[i])}'
              ':t=q:w=$equalizerQ:g=${solved[i].toStringAsFixed(2)}',
    ];
    return 'format=doublep,@eq:lavfi=[${filters.join(',')}]';
  }

  @override
  bool operator ==(Object other) =>
      other is EqualizerState &&
      other.enabled == enabled &&
      other.preset == preset &&
      other.autoVolume == autoVolume &&
      _sameGains.equals(other.gains, gains);

  @override
  int get hashCode =>
      Object.hash(enabled, preset, autoVolume, Object.hashAll(gains));
}

String _number(double v) =>
    v == v.roundToDouble() ? '${v.toInt()}' : v.toString();

/// Longest name of a user preset, in characters.
const int equalizerPresetNameMax = 40;

/// A preset the user saved. [name] is kept trimmed.
class EqualizerUserPreset {
  EqualizerUserPreset({
    required this.id,
    required String name,
    required List<double> gains,
  }) : name = name.trim(),
       gains = _bands(gains);

  final String id;
  final String name;
  final List<double> gains;

  @override
  bool operator ==(Object other) =>
      other is EqualizerUserPreset &&
      other.id == id &&
      other.name == name &&
      _sameGains.equals(other.gains, gains);

  @override
  int get hashCode => Object.hash(id, name, Object.hashAll(gains));
}

/// Start of the id of the preset made from a chosen headphone; there is one at
/// most. Its name is the headphone's, so it may be longer than
/// [equalizerPresetNameMax] or repeat another preset's.
const String equalizerHeadphoneIdPrefix = 'headphone:';

bool isHeadphonePreset(String? id) =>
    id != null && id.startsWith(equalizerHeadphoneIdPrefix);

enum EqualizerNameProblem { empty, tooLong, taken }

/// Why [name] cannot be the name of a user preset next to [others] (leave the
/// renamed one out), or null. Built-in names are translated, so the UI checks
/// those.
EqualizerNameProblem? equalizerNameProblem(
  String name,
  Iterable<EqualizerUserPreset> others,
) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return EqualizerNameProblem.empty;
  if (trimmed.runes.length > equalizerPresetNameMax) {
    return EqualizerNameProblem.tooLong;
  }
  final lower = trimmed.toLowerCase();
  if (others.any((p) => p.name.toLowerCase() == lower)) {
    return EqualizerNameProblem.taken;
  }
  return null;
}

/// Sample rate the response is computed at.
/// shortcut: the 8 and 16 kHz filters are a little wider at 96 kHz and up, so
/// the peak there can be 0.5 dB higher for a preset (1.6 at most seen); pass
/// the file's rate if hi-res files are heard to clip.
const double _responseRate = 48000;

/// Level of the ten filters together at [hz], dB (RBJ peaking biquads).
/// [filterGains] come from [equalizerFilterGains], not the band levels.
double equalizerResponseDb(List<double> filterGains, double hz) {
  final w = 2 * math.pi * hz / _responseRate;
  final cos1 = math.cos(w), sin1 = math.sin(w);
  final cos2 = math.cos(2 * w), sin2 = math.sin(2 * w);
  double power(double c0, double c1, double c2) {
    final re = c0 + c1 * cos1 + c2 * cos2;
    final im = c1 * sin1 + c2 * sin2;
    return re * re + im * im;
  }

  var db = 0.0;
  for (var i = 0; i < filterGains.length; i++) {
    if (filterGains[i] == 0) continue;
    final a = math.pow(10, filterGains[i] / 40).toDouble();
    final w0 = 2 * math.pi * equalizerFrequencies[i] / _responseRate;
    final alpha = math.sin(w0) / (2 * equalizerQ);
    final b1 = -2 * math.cos(w0);
    final num = power(1 + alpha * a, b1, 1 - alpha * a);
    final den = power(1 + alpha / a, b1, 1 - alpha / a);
    db += 10 * math.log(num / den) / math.ln10;
  }
  return db;
}

/// Points of the log grid from 20 Hz to 20 kHz (about 48 per octave).
const int _peakPoints = 481;

/// Highest point of the response, dB; 0 when nothing rises above 0.
double equalizerPeakDb(List<double> filterGains) {
  var peak = 0.0;
  for (var i = 0; i < _peakPoints; i++) {
    final hz = 20 * math.pow(1000, i / (_peakPoints - 1)).toDouble();
    peak = math.max(peak, equalizerResponseDb(filterGains, hz));
  }
  return peak;
}

/// Filters smaller than this are left out, dB.
const double _silentGainDb = 0.05;

/// The gain to give each filter so that the response of all of them together
/// is [levels] at the ten centre frequencies. Neighbouring filters overlap, so
/// a gain can lie beyond [equalizerMaxDb].
List<double> equalizerFilterGains(List<double> levels) {
  final n = equalizerFrequencies.length;
  final gains = List.filled(n, 0.0);
  // The response is nearly linear in the gains: a few corrections are enough.
  for (var round = 0; round < 4; round++) {
    final error = [
      for (var i = 0; i < n; i++)
        levels[i] - equalizerResponseDb(gains, equalizerFrequencies[i]),
    ];
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        gains[i] += _inverse[i][j] * error[j];
      }
    }
  }
  return [for (final g in gains) g.abs() < _silentGainDb ? 0.0 : g];
}

/// Inverse of the matrix whose column j is the response at the ten centre
/// frequencies of filter j alone at +1 dB (Gauss-Jordan; the diagonal
/// dominates, so no pivoting).
final List<List<double>> _inverse = () {
  final n = equalizerFrequencies.length;
  final rows = [
    for (var i = 0; i < n; i++)
      [
        for (var j = 0; j < n; j++)
          equalizerResponseDb([
            for (var k = 0; k <= j; k++) k == j ? 1.0 : 0.0,
          ], equalizerFrequencies[i]),
        for (var j = 0; j < n; j++) i == j ? 1.0 : 0.0,
      ],
  ];
  for (var col = 0; col < n; col++) {
    final pivot = rows[col][col];
    for (var k = 0; k < 2 * n; k++) {
      rows[col][k] /= pivot;
    }
    for (var row = 0; row < n; row++) {
      if (row == col) continue;
      final factor = rows[row][col];
      for (var k = 0; k < 2 * n; k++) {
        rows[row][k] -= factor * rows[col][k];
      }
    }
  }
  return [for (final row in rows) row.sublist(n)];
}();
