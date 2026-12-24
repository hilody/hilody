/// The user's saved order and switches of a list of plugin sources.
library;

/// The saved choice for one source: its place in the list (the list order) and
/// its switch.
class SourcePref {
  const SourcePref(this.id, {required this.on});

  final String id;
  final bool on;

  Map<String, Object?> toJson() => {'id': id, 'on': on};

  @override
  bool operator ==(Object other) =>
      other is SourcePref && other.id == id && other.on == on;

  @override
  int get hashCode => Object.hash(id, on);
}

/// Reads the stored list `[{id, on}]`. Throws [FormatException] when the value
/// is not a list; a malformed item is skipped (the rest of the list stays) and
/// a repeated id keeps its first entry.
List<SourcePref> decodeSourcePrefs(Object? json) {
  if (json is! List) throw const FormatException('source prefs: not a list');
  final seen = <String>{};
  final prefs = <SourcePref>[];
  for (final item in json) {
    if (item is! Map || item['id'] is! String || item['on'] is! bool) continue;
    final id = item['id'] as String;
    if (seen.add(id)) prefs.add(SourcePref(id, on: item['on'] as bool));
  }
  return prefs;
}

/// [installed] in the user's order. Saved ids come first in the saved order and
/// with the saved switch; sources that are not saved follow as they are; saved
/// ids of removed sources drop out.
List<T> orderBySourcePrefs<T>(
  List<SourcePref> saved,
  List<T> installed, {
  required String Function(T) idOf,
  required T Function(T, bool) withSwitch,
}) {
  final byId = {for (final s in installed) idOf(s): s};
  final ordered = <T>[];
  final used = <String>{};
  for (final pref in saved) {
    final source = byId[pref.id];
    if (source == null || !used.add(pref.id)) continue;
    ordered.add(withSwitch(source, pref.on));
  }
  for (final source in installed) {
    if (used.add(idOf(source))) ordered.add(source);
  }
  return ordered;
}
