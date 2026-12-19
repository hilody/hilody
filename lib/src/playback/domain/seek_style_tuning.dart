import '../../platform/domain/setting.dart';
import 'seek_bar_options.dart';
import 'seek_bar_style.dart';
import 'seek_style_choice.dart';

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
final Map<String, List<String>> _strandsKeys = {
  'count': _names(StrandsCount.values),
  'amplitude': _names(SquiggleAmplitude.values),
  'motion': _names(SquiggleMotion.values),
  'thumb': _names(SeekThumb.values),
};
final Map<String, List<String>> _flatKeys = {
  'thickness': _names(FlatThickness.values),
  'stroke': _names(FlatStroke.values),
  'thumb': _names(SeekThumb.values),
  'effect': _names(FlatEffect.values),
};

/// A plugin style keeps its values under `plugin:<installId>`. Which keys
/// apply depends on the base of the plugin, which the tuning does not know, so
/// the entry may hold the keys of every group (they never clash: `thumb` has
/// one value set) plus the plugin-only `colour`. Readers and writers pass the
/// group of the plugin's base; keys of another group are ignored on read and
/// dropped on the next write.
final Map<String, List<String>> _pluginKeys = {
  ..._waveKeys,
  ..._squiggleKeys,
  ..._strandsKeys,
  ..._flatKeys,
  'colour': ['plugin', 'mine'],
};

List<String> _names(List<Enum> values) => [for (final v in values) v.name];

/// Whether [id] names a plugin style (`plugin:<installId>`, id shape checked).
bool isPluginTuningId(String id) => seekPluginIdOf(id) != null;

/// Whether [id] names a skin style (`skin:<installId>`, id shape checked).
bool isSkinTuningId(String id) => seekSkinIdOf(id) != null;

bool _isCustomTuningId(String id) => isPluginTuningId(id) || isSkinTuningId(id);

/// The option keys (with their valid value names) of the style [id], or null
/// when [id] is no style this build knows.
Map<String, List<String>>? seekOptionKeysOf(String id) {
  if (_isCustomTuningId(id)) return _pluginKeys;
  for (final s in SeekBarStyle.values) {
    if (s.name != id) continue;
    return switch (s) {
      SeekBarStyle.bars ||
      SeekBarStyle.dots ||
      SeekBarStyle.line ||
      SeekBarStyle.mirror => _waveKeys,
      SeekBarStyle.squiggle => _squiggleKeys,
      SeekBarStyle.strands => _strandsKeys,
      SeekBarStyle.flat => _flatKeys,
    };
  }
  return null;
}

/// The values a built-in style starts from (app defaults), as value names, or
/// null for an unknown id. A plugin style has no app default: its origin is
/// `pluginOrigin(spec).values`, passed by the caller.
Map<String, String>? seekOriginOf(String id) {
  if (_isCustomTuningId(id)) return null;
  for (final s in SeekBarStyle.values) {
    if (s.name != id) continue;
    final json = switch (s) {
      SeekBarStyle.bars ||
      SeekBarStyle.dots ||
      SeekBarStyle.line ||
      SeekBarStyle.mirror => WaveSeekOptions.defaults.toJson(),
      SeekBarStyle.squiggle => SquiggleSeekOptions.defaults.toJson(),
      SeekBarStyle.strands => StrandsSeekOptions.defaults.toJson(),
      SeekBarStyle.flat => FlatSeekOptions.defaults.toJson(),
    };
    return {for (final e in json.entries) e.key: e.value! as String};
  }
  return null;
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
  List<String> changedKeys(
    String id,
    Map<String, String> origin, {
    Set<String> locked = const {},
  }) {
    final entry = _normalised(id, _styles[id], origin, locked);
    return (entry?.keys.toList() ?? <String>[])..sort();
  }

  /// [id] with [key] set to [value] (a value equal to the origin removes the
  /// key). Unknown id, key or value changes nothing but still drops stale
  /// parts of that entry. A plugin id needs its [origin]; its [locked] keys
  /// are never stored.
  SeekStyleTuning withValue(
    String id,
    String key,
    String value, {
    Map<String, String>? origin,
    Set<String> locked = const {},
  }) => _write(id, origin, locked, (entry) => entry[key] = value);

  /// [id] without [key] (back to the origin value for it).
  SeekStyleTuning withoutKey(
    String id,
    String key, {
    Map<String, String>? origin,
    Set<String> locked = const {},
  }) => _write(id, origin, locked, (entry) => entry.remove(key));

  /// The stored changes of [id] (a copy), or null when it has none. With
  /// [withEntry] it lets a reset be undone with the exact previous values.
  Map<String, String>? entryOf(String id) {
    final entry = _styles[id];
    return entry == null ? null : Map.unmodifiable(entry);
  }

  /// [id] with the stored changes [entry] (as [entryOf] gave them) put back;
  /// null removes the entry.
  SeekStyleTuning withEntry(String id, Map<String, String>? entry) {
    final styles = Map.of(_styles);
    if (entry == null || entry.isEmpty) {
      styles.remove(id);
    } else {
      styles[id] = Map.unmodifiable(entry);
    }
    return SeekStyleTuning._(styles);
  }

  /// [id] back to its origin.
  SeekStyleTuning withoutStyle(String id) {
    if (!_styles.containsKey(id)) return this;
    return SeekStyleTuning._(Map.of(_styles)..remove(id));
  }

  SeekStyleTuning _write(
    String id,
    Map<String, String>? origin,
    Set<String> locked,
    void Function(Map<String, String> entry) edit,
  ) {
    final base = origin ?? seekOriginOf(id);
    if (base == null) return this;
    final entry = Map<String, String>.of(_styles[id] ?? const {});
    edit(entry);
    final next = _normalised(id, entry, base, locked);
    final styles = Map.of(_styles);
    if (next == null) {
      styles.remove(id);
    } else {
      styles[id] = next;
    }
    return SeekStyleTuning._(styles);
  }

  /// [entry] without keys outside the group, invalid values, [locked] keys
  /// and values equal to [origin]; null when nothing is left. For a plugin
  /// style the group is the keys of [origin] (its base, plus `colour` when the
  /// plugin has own colours).
  static Map<String, String>? _normalised(
    String id,
    Map<String, String>? entry,
    Map<String, String> origin,
    Set<String> locked,
  ) {
    final keys = seekOptionKeysOf(id);
    if (keys == null || entry == null) return null;
    final custom = _isCustomTuningId(id);
    final kept = <String, String>{
      for (final e in entry.entries)
        if ((keys[e.key]?.contains(e.value) ?? false) &&
            origin[e.key] != e.value &&
            !locked.contains(e.key) &&
            (!custom || origin.containsKey(e.key)))
          e.key: e.value,
    };
    return kept.isEmpty ? null : kept;
  }

  /// [origin] with the stored values of [id] over it, only when [id] belongs
  /// to the group [keys] the caller reads (squiggle and flat share `thumb`).
  /// A plugin entry may hold keys of other groups and `colour`: only the keys
  /// of [keys] count, and never a [locked] one.
  Map<String, Object?> _overlay(
    String id,
    Map<String, List<String>> keys,
    Map<String, Object?> origin,
    Set<String> locked,
  ) {
    final stored = _styles[id];
    if (stored == null) return origin;
    if (!_isCustomTuningId(id) && !identical(seekOptionKeysOf(id), keys)) {
      return origin;
    }
    return {
      ...origin,
      for (final e in stored.entries)
        if (keys.containsKey(e.key) && !locked.contains(e.key)) e.key: e.value,
    };
  }

  /// The stored `colour` of a plugin or skin style [id] (`plugin` | `mine`);
  /// null when the user set none. Only meaningful for a style with own colours:
  /// callers pass [ownColours] so the value is dropped for the others.
  String? colourOf(String id, {required bool ownColours}) {
    if (!ownColours || !_isCustomTuningId(id)) return null;
    final entry = _styles[id];
    return entry == null ? null : entry['colour'];
  }

  /// The options of the wave style [id] over [origin] (default: app defaults).
  WaveSeekOptions waveOptions(
    String id, {
    WaveSeekOptions origin = WaveSeekOptions.defaults,
    Set<String> locked = const {},
  }) => WaveSeekOptions.fromJson(
    _overlay(id, _waveKeys, origin.toJson(), locked),
  );

  SquiggleSeekOptions squiggleOptions(
    String id, {
    SquiggleSeekOptions origin = SquiggleSeekOptions.defaults,
    Set<String> locked = const {},
  }) => SquiggleSeekOptions.fromJson(
    _overlay(id, _squiggleKeys, origin.toJson(), locked),
  );

  StrandsSeekOptions strandsOptions(
    String id, {
    StrandsSeekOptions origin = StrandsSeekOptions.defaults,
    Set<String> locked = const {},
  }) => StrandsSeekOptions.fromJson(
    _overlay(id, _strandsKeys, origin.toJson(), locked),
  );

  FlatSeekOptions flatOptions(
    String id, {
    FlatSeekOptions origin = FlatSeekOptions.defaults,
    Set<String> locked = const {},
  }) => FlatSeekOptions.fromJson(
    _overlay(id, _flatKeys, origin.toJson(), locked),
  );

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
