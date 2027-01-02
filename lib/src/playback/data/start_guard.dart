import 'package:drift/drift.dart';

import '../../database/app_database.dart';
import '../../database/tables.dart';
import '../../media/domain/remote_sources.dart';
import '../../media/domain/remote_track_info.dart';
import '../../media/domain/track_id.dart';
import '../domain/playable.dart';
import 'track_info_rows.dart' show trackInfoChunkSize;

/// A list that must not replace the running queue: [first] is the song the
/// play would start with, [reason] why it cannot play, [count] the size of
/// the list. Becomes the player's one notice.
class StartRefusal {
  const StartRefusal({
    required this.first,
    required this.reason,
    required this.count,
  });

  final TrackId first;
  final UnplayableReason reason;
  final int count;
}

/// Decides, before a play replaces the queue, whether the list is worth
/// starting: a refusal when nothing in it can play. Null lets it through.
typedef StartGuard = Future<StartRefusal?> Function(
  List<TrackId> tracks,
  int startIndex,
);

/// The part of a track row the guard needs: [remote] is set only for an
/// online row of a plugin source.
typedef StartRow = ({TrackId id, RemoteTrackInfo? remote});

/// Loads the rows of one chunk of ids; an id without a row is left out.
typedef StartRowLoader = Future<List<StartRow>> Function(List<TrackId> ids);

/// What the guard knows about the plugin sources once it is really loaded:
/// the plugin rows ([sources], for removed ones) and the install ids the
/// player's own gate locks ([locked]: Pro state, folders on disk, last-used
/// sources). A lock never comes from [sources].
class StartSources {
  const StartSources({required this.sources, required this.locked});

  final RemoteSources sources;
  final Set<String> locked;

  /// Removed wins over locked; anything else may play.
  TrackSourceState stateOf(RemoteTrackInfo? remote) {
    if (remote == null) return TrackSourceState.available;
    if (sources.stateOf(remote) == TrackSourceState.removed) {
      return TrackSourceState.removed;
    }
    return locked.contains(remote.installId)
        ? TrackSourceState.locked
        : TrackSourceState.available;
  }
}

/// Gives the loaded [StartSources]; null when they could not be loaded in
/// time.
typedef LoadedSources = Future<StartSources?> Function();

/// Refuses [tracks] only when **every** song in it is an online row whose
/// source is removed or locked ([playsWhileLocked] lets a locked one through). Reads the rows in chunks of
/// [trackInfoChunkSize], the chunk of [startIndex] first, and lets the list
/// through at the first song that is not online or may play, so a normal list
/// costs one chunk and never waits for the plugin state. Only a chunk that
/// holds nothing but online rows asks [sources]. A song without a row and a
/// source state that cannot be loaded let the list through: the player still
/// skips what cannot play. Errors of [loadRows] and
/// [sources] propagate.
Future<StartRefusal?> checkStart({
  required List<TrackId> tracks,
  required int startIndex,
  required StartRowLoader loadRows,
  required LoadedSources sources,
  bool Function(TrackId id)? playsWhileLocked,
  int chunkSize = trackInfoChunkSize,
}) async {
  final chunkCount = (tracks.length + chunkSize - 1) ~/ chunkSize;
  final first = startIndex ~/ chunkSize;
  final order = [
    first,
    for (var i = 0; i < chunkCount; i++)
      if (i != first) i,
  ];
  final start = tracks[startIndex];
  StartSources? loaded;
  RemoteTrackInfo? startRemote;
  for (final chunk in order) {
    final end = (chunk + 1) * chunkSize;
    final ids = {
      for (final id in tracks.sublist(
        chunk * chunkSize,
        end > tracks.length ? tracks.length : end,
      ))
        id.value: id,
    }.values.toList();
    final rows = {for (final r in await loadRows(ids)) r.id.value: r};
    final online = <(TrackId, RemoteTrackInfo)>[];
    for (final id in ids) {
      final remote = rows[id.value]?.remote;
      if (remote == null) return null;
      online.add((id, remote));
      if (id == start) startRemote = remote;
    }
    final state = loaded ??= await sources();
    if (state == null) return null;
    for (final (id, remote) in online) {
      final of = state.stateOf(remote);
      if (of == TrackSourceState.available ||
          of == TrackSourceState.locked &&
              (playsWhileLocked?.call(id) ?? false)) {
        return null;
      }
    }
  }
  final reason = loaded!.stateOf(startRemote) == TrackSourceState.locked
      ? UnplayableReason.proLocked
      : UnplayableReason.sourceRemoved;
  return StartRefusal(first: start, reason: reason, count: tracks.length);
}

/// The rows of [ids] (at most one chunk) in one query. A row is online when
/// it is a `remote` row of a plugin source (also a soft-deleted one).
Future<List<StartRow>> loadStartRows(AppDatabase db, List<TrackId> ids) async {
  if (ids.isEmpty) return const [];
  final marks = List.filled(ids.length, '?').join(',');
  final rows = await db
      .customSelect(
        'SELECT t.id AS id, t.status AS status, t.source_id AS source_id, '
        't.locator AS locator, s.root AS root, s.account AS account '
        'FROM tracks t LEFT JOIN sources s ON s.id = t.source_id '
        "AND s.kind = 'plugin' AND s.root IS NOT NULL "
        'WHERE t.id IN ($marks)',
        variables: [for (final id in ids) Variable.withInt(id.value)],
      )
      .get();
  return [
    for (final r in rows)
      (
        id: TrackId(r.read<int>('id')),
        remote:
            r.read<String>('status') == TrackStatus.remote &&
                r.read<String?>('root') != null
            ? RemoteTrackInfo(
                sourceId: r.read<int>('source_id'),
                installId: r.read<String>('root'),
                account: r.read<String?>('account'),
                locator: r.read<String>('locator'),
              )
            : null,
      ),
  ];
}
