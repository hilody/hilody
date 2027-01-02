import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../database/app_database.dart';
import '../../database/tables.dart';
import '../../database/track_visibility.dart';
import '../../media/domain/remote_sources.dart';
import '../../media/domain/remote_track_info.dart';
import '../../media/domain/track_id.dart';
import '../domain/playable.dart';
import '../domain/remote_origin.dart';
import 'start_guard.dart';
import 'track_info_rows.dart' show trackInfoChunkSize;

final _log = Logger('ChosenVersionResolver');

/// Answers a plugin song the user chose another version for with that version,
/// one step deep. It wraps every other resolver, so the version is played as
/// it would be on its own (a downloaded file, a local one). Any doubt keeps
/// the inner answer: the app never moves to another source by itself.
class ChosenVersionResolver implements PlayableResolver {
  ChosenVersionResolver(this.inner, this._db, {required this._sources});

  final PlayableResolver inner;
  final AppDatabase _db;

  /// The source state once loaded; null when it is not.
  final LoadedSources _sources;

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async {
    final answers = await inner.resolve(ids);
    final streamed = [
      for (final MapEntry(:key, :value) in answers.entries)
        if (value case RemoteStream(origin: PluginOrigin())) key,
    ];
    if (streamed.isEmpty) return answers;
    try {
      final chosen = await _chosen(streamed);
      if (chosen.isEmpty) return answers;
      final usable = await _allowed(chosen);
      if (usable.isEmpty) return answers;
      final others = await inner.resolve([...usable.values.toSet()]);
      return {
        ...answers,
        for (final MapEntry(key: id, value: version) in usable.entries)
          if (others[version] case final got?
              when got is LocalFile || got is RemoteStream)
            id: got,
      };
    } on Object catch (e) {
      _log.warning('playing a chosen version failed: ${e.runtimeType}');
      return answers;
    }
  }

  /// Song -> the row of the version the user chose for it.
  Future<Map<TrackId, TrackId>> _chosen(List<TrackId> ids) async {
    final out = <TrackId, TrackId>{};
    for (final chunk in _chunks(ids)) {
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await _db
          .customSelect(
            'SELECT t.id AS id, v.id AS version FROM tracks t '
            'JOIN sources s ON s.id = t.source_id '
            "AND s.kind = '${SourceKind.plugin}' "
            'JOIN play_matches m ON m.from_install = s.root '
            'AND m.item_id = t.locator AND m.chosen = 1 '
            'JOIN tracks v ON v.uid = m.track_uid '
            'WHERE t.id IN ($marks) AND v.id != t.id '
            // A Library song the user removed is no longer its version.
            'AND (m.target_install IS NOT NULL OR ${visibleTrackWhere('v')})',
            variables: [for (final id in chunk) Variable.withInt(id.value)],
          )
          .get();
      for (final row in rows) {
        out[TrackId(row.read<int>('id'))] = TrackId(row.read<int>('version'));
      }
    }
    return out;
  }

  /// [chosen] without the pairs where either source may not play now. A stream
  /// answer does not prove its source is open, so the Free limit is asked for
  /// both, and an unknown state changes nothing.
  Future<Map<TrackId, TrackId>> _allowed(Map<TrackId, TrackId> chosen) async {
    final state = await _sources();
    if (state == null) return const {};
    final remotes = <TrackId, RemoteTrackInfo?>{};
    for (final chunk in _chunks({...chosen.keys, ...chosen.values}.toList())) {
      for (final row in await loadStartRows(_db, chunk)) {
        remotes[row.id] = row.remote;
      }
    }
    bool open(TrackId id) =>
        remotes.containsKey(id) &&
        state.stateOf(remotes[id]) == TrackSourceState.available;
    return {
      for (final MapEntry(:key, :value) in chosen.entries)
        if (open(key) && open(value)) key: value,
    };
  }

  static Iterable<List<TrackId>> _chunks(List<TrackId> ids) sync* {
    for (var i = 0; i < ids.length; i += trackInfoChunkSize) {
      yield ids.skip(i).take(trackInfoChunkSize).toList();
    }
  }
}
