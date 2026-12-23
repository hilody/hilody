/// The sources a song lookup asks, in the user's order.
library;

import '../../../plugins/domain/sources/source_prefs.dart';

class SongSource {
  const SongSource(this.id, this.name, {this.enabled = true});

  /// The plugin's install id.
  final String id;
  final String name;
  final bool enabled;

  @override
  bool operator ==(Object other) =>
      other is SongSource &&
      other.id == id &&
      other.name == name &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(id, name, enabled);
}

/// [installed], in install order and all on, as the user ordered and switched
/// them. A new plugin is on wherever it came from: it is only asked when the
/// user asks.
List<SongSource> applySongSourcePrefs(
  List<SourcePref> saved,
  List<SongSource> installed,
) => orderBySourcePrefs(
  saved,
  installed,
  idOf: (s) => s.id,
  withSwitch: (s, on) => SongSource(s.id, s.name, enabled: on),
);
