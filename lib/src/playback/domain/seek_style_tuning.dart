import '../../platform/domain/setting.dart';
import 'seek_bar_options.dart';
import 'seek_bar_style.dart';

/// Option keys of each base group and the value names each key accepts.
final Map<String, List<String>> _waveKeys = {
  'density': _names(WaveDensity.values),
  'rest': _names(WaveRest.values),
  'feedback': _names(WaveFeedback.values),
};
final Map<String, List<String>> _squiggleKeys = {
  'amplitude': _names(SquiggleAmplitude.values),
  'wavelength': _names(SquiggleWavelength.values),
  'motion': _names(SquiggleMotion.values),
  'thumb': _names(SeekThumb.values),
};
final Map<String, List<String>> _flatKeys = {
  'thickness': _names(FlatThickness.values),
  'stroke': _names(FlatStroke.values),
  'thumb': _names(SeekThumb.values),
  'effect': _names(FlatEffect.values),
};

List<String> _names(List<Enum> values) => [for (final v in values) v.name];

/// The option keys (with their valid value names) of the style [id], or null
/// when [id] is no style this build knows.
Map<String, List<String>>? seekOptionKeysOf(String id) {
  for (final s in SeekBarStyle.values) {
    if (s.name != id) continue;
    if (waveSeekBarStyles.contains(s)) return _waveKeys;
    return s == SeekBarStyle.squiggle ? _squiggleKeys : _flatKeys;
  }
  return null;
}

/// The values a built-in style starts from (app defaults), as value names, or
/// null for an unknown id.
Map<String, String>? seekOriginOf(String id) {
  final keys = seekOptionKeysOf(id);
  if (keys == null) return null;
  final json = keys == _waveKeys
      ? WaveSeekOptions.defaults.toJson()
      : keys == _squiggleKeys
      ? SquiggleSeekOptions.defaults.toJson()
      : FlatSeekOptions.defaults.toJson();
  return {for (final e in json.entries) e.key: e.value! as String};
}

/// What the user changed of each style, only the values that differ from that
/// style's origin. Reset always goes back to the origin, so a style never
/// borrows another's values. Immutable; every write normalises the whole entry
/// of its style against the origin it is given.
class SeekStyleTuning {
  SeekStyleTuning._(this._styles);

  static final empty = SeekStyleTuning._(Map.unmodifiable({}));

  /// Lenient: a non-map gives [empty]; an entry that is no map, an unknown
  /// style, an unknown key or a value that names no member is skipped, the
  /// rest is kept. The skipped parts leave the store on the next write.
  factory SeekStyleTuning.fromJson(Object? json) {
    if (json is! Map) return empty;
    final styles = <String, Map<String, String>>{};
    for (final e in json.entries) {
      final keys = seekOptionKeysOf(e.key.toString());
      final entry = e.value;
      if (keys == null || entry is! Map) continue;
      final kept = <String, String>{};
      for (final o in entry.entries) {
        final valid = keys[o.key.toString()];
        final v = o.value;
        if (valid != null && v is String && valid.contains(v)) {
          kept[o.key.toString()] = v;
        }
      }
      if (kept.isNotEmpty) styles[e.key.toString()] = kept;
    }
    return SeekStyleTuning._(styles);
  }

  final Map<String, Map<String, String>> _styles;

  Map<String, Object?> toJson() => {
    for (final id in _sortedIds) id: Map<String, String>.of(_styles[id]!),
  };

  List<String> get _sortedIds => _styles.keys.toList()..sort();

  /// The keys of [id] that differ from [origin], sorted. Reads the normalised
  /// view, so a stored value equal to a moved origin does not count.
  List<String> changedKeys(String id, Map<String, String> origin) {
    final entry = _normalised(id, _styles[id], origin);
    return (entry?.keys.toList() ?? <String>[])..sort();
  }

  /// [id] with [key] set to [value] (a value equal to the origin removes the
  /// key). Unknown id, key or value changes nothing but still drops stale
  /// parts of that entry.
  SeekStyleTuning withValue(
    String id,
    String key,
    String value, {
    Map<String, String>? origin,
  }) => _write(id, origin, (entry) => entry[key] = value);

  /// [id] without [key] (back to the origin value for it).
  SeekStyleTuning withoutKey(
    String id,
    String key, {
    Map<String, String>? origin,
  }) => _write(id, origin, (entry) => entry.remove(key));

  /// [id] back to its origin.
  SeekStyleTuning withoutStyle(String id) {
    if (!_styles.containsKey(id)) return this;
    return SeekStyleTuning._(Map.of(_styles)..remove(id));
  }

  SeekStyleTuning _write(
    String id,
    Map<String, String>? origin,
    void Function(Map<String, String> entry) edit,
  ) {
    final base = origin ?? seekOriginOf(id);
    if (base == null) return this;
    final entry = Map<String, String>.of(_styles[id] ?? const {});
    edit(entry);
    final next = _normalised(id, entry, base);
    final styles = Map.of(_styles);
    if (next == null) {
      styles.remove(id);
    } else {
      styles[id] = next;
    }
    return SeekStyleTuning._(styles);
  }

  /// [entry] without keys outside the group, invalid values and values equal
  /// to [origin]; null when nothing is left.
  static Map<String, String>? _normalised(
    String id,
    Map<String, String>? entry,
    Map<String, String> origin,
  ) {
    final keys = seekOptionKeysOf(id);
    if (keys == null || entry == null) return null;
    final kept = <String, String>{
      for (final e in entry.entries)
        if ((keys[e.key]?.contains(e.value) ?? false) &&
            origin[e.key] != e.value)
          e.key: e.value,
    };
    return kept.isEmpty ? null : kept;
  }

  /// [origin] with the stored values of [id] over it, only when [id] belongs
  /// to the group [keys] the caller reads (squiggle and flat share `thumb`).
  Map<String, Object?> _overlay(
    String id,
    Map<String, List<String>> keys,
    Map<String, Object?> origin,
  ) => identical(seekOptionKeysOf(id), keys)
      ? {...origin, ...?_styles[id]}
      : origin;

  /// The options of the wave style [id] over [origin] (default: app defaults).
  WaveSeekOptions waveOptions(
    String id, {
    WaveSeekOptions origin = WaveSeekOptions.defaults,
  }) => WaveSeekOptions.fromJson(_overlay(id, _waveKeys, origin.toJson()));

  SquiggleSeekOptions squiggleOptions(
    String id, {
    SquiggleSeekOptions origin = SquiggleSeekOptions.defaults,
  }) => SquiggleSeekOptions.fromJson(
    _overlay(id, _squiggleKeys, origin.toJson()),
  );

  FlatSeekOptions flatOptions(
    String id, {
    FlatSeekOptions origin = FlatSeekOptions.defaults,
  }) => FlatSeekOptions.fromJson(_overlay(id, _flatKeys, origin.toJson()));

  /// Canonical form: sorted ids, sorted keys.
  late final String _canonical = [
    for (final id in _sortedIds)
      '$id:${(_styles[id]!.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join(',')}',
  ].join(';');

  @override
  bool operator ==(Object other) =>
      other is SeekStyleTuning && other._canonical == _canonical;

  @override
  int get hashCode => _canonical.hashCode;
}

/// Settings key `playback.seek_bar_tuning`. Older per-group keys are not read.
final Setting<SeekStyleTuning> seekStyleTuningSetting = Setting(
  'playback.seek_bar_tuning',
  SeekStyleTuning.empty,
  decode: SeekStyleTuning.fromJson,
  encode: (v) => v.toJson(),
);
