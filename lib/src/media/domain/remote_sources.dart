import 'package:collection/collection.dart';

import 'remote_track_info.dart';

/// Whether the source of an online song can play it now.
enum TrackSourceState {
  /// The plugin is installed, is the same install and is not locked.
  available,

  /// No plugin row, a removed one, not a streaming plugin, or another
  /// install (another `account`) than the one that wrote the song.
  removed,

  /// The plugin is installed but the Free rule locks it.
  locked,
}

/// One streaming plugin install as the state rule sees it.
class RemoteSourceEntry {
  const RemoteSourceEntry({
    required this.name,
    required this.live,
    required this.account,
    required this.locked,
  });

  /// The plugin's name; a removed plugin keeps its last one.
  final String name;

  /// Not a tombstone.
  final bool live;

  /// `sources.account` of this install (null = repository install).
  final String? account;

  /// The Free rule locks it (only meaningful while [live]).
  final bool locked;

  @override
  bool operator ==(Object other) =>
      other is RemoteSourceEntry &&
      name == other.name &&
      live == other.live &&
      account == other.account &&
      locked == other.locked;

  @override
  int get hashCode => Object.hash(name, live, account, locked);

  @override
  String toString() => 'RemoteSourceEntry';
}

/// What every screen asks about an online song: can its source play it now.
/// Immutable, with value equality, so a rebuild that changes no fact notifies
/// nobody. [unknown] (the rows have not arrived or cannot be read) differs
/// from a loaded state without rows, where a remote song is removed.
class RemoteSources {
  /// The loaded state: [entries] by install id, tombstones included.
  RemoteSources(Map<String, RemoteSourceEntry> entries)
    : _entries = Map.unmodifiable(entries);

  const RemoteSources._unknown() : _entries = null;

  /// Nothing is known yet: every song reads as available.
  static const unknown = RemoteSources._unknown();

  final Map<String, RemoteSourceEntry>? _entries;

  static const _equality = MapEquality<String, RemoteSourceEntry>();

  /// The state of the source of [remote]; a song without one is available.
  TrackSourceState stateOf(RemoteTrackInfo? remote) {
    if (remote == null) return TrackSourceState.available;
    final entry = _entries?[remote.installId];
    if (entry != null && entry.account != remote.account) {
      return TrackSourceState.removed;
    }
    return stateOfInstall(remote.installId);
  }

  /// A browsed card belongs to the current install and has no saved account.
  TrackSourceState stateOfInstall(String installId) {
    final entries = _entries;
    if (entries == null) return TrackSourceState.available;
    final entry = entries[installId];
    if (entry == null || !entry.live) {
      return TrackSourceState.removed;
    }
    return entry.locked ? TrackSourceState.locked : TrackSourceState.available;
  }

  /// The name of plugin [installId], a removed one included; null when no
  /// row exists (or nothing is known yet).
  String? nameOf(String installId) => _entries?[installId]?.name;

  /// Whether a removed plugin of this song comes back when the user installs
  /// it again: a repository install does (its source is the same), a file or
  /// link install gets a new account and does not.
  bool returnsOnReinstall(RemoteTrackInfo remote) => remote.account == null;

  /// Whether any song can be removed or locked: false while unknown and when
  /// there is no streaming row, so callers may skip their per-song work.
  /// A removal keeps the row, so a song of a removed plugin has its row. The
  /// exception: a removed file or link install whose id comes back as another
  /// plugin kind leaves the streaming set; [stateOf] says removed while this
  /// is false, and a caller that skipped its work falls back to the player's
  /// own skip.
  bool get mayBlock => _entries != null && _entries.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is RemoteSources &&
      (_entries == null || other._entries == null
          ? _entries == other._entries
          : _equality.equals(_entries, other._entries));

  @override
  int get hashCode => _entries == null ? 0 : _equality.hash(_entries);

  @override
  String toString() => 'RemoteSources';
}
