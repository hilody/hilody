import 'package:drift/drift.dart' show QueryRow, TableUpdate, Variable;

import '../../../database/database.dart';
import '../../../media/domain/library_keys.dart';
import '../../domain/scan/album_grouping.dart';
import 'scan_yield.dart';

/// Maximum tracks in one `(source_id, dir)` subgroup for folder-based R1
/// grouping. Larger folders (e.g. a flat "Downloads" dump) are left alone (R3).
const int albumResolveMaxFolderTracks = 50;

/// Base-title keys queried per batch when running incrementally.
const int _titleChunk = 250;

/// Track rows updated per transaction.
const int _writeChunk = 500;

/// Track ids queried per batch when loading `track_artists`.
const int _artistIdChunk = 500;

/// Summary of one [albumResolvePass] run.
class AlbumResolveResult {
  const AlbumResolveResult({this.tracksUpdated = 0, this.ownersUpdated = 0});

  final int tracksUpdated;
  final int ownersUpdated;
}

class _TrackRow {
  const _TrackRow({
    required this.id,
    required this.sourceId,
    required this.sourceKind,
    required this.status,
    required this.lib,
    required this.dir,
    required this.hasAlbumArtistTag,
    required this.baseArtistKey,
    required this.baseTitleKey,
    required this.albumArtistKey,
    required this.albumTitleKey,
    required this.year,
    required this.mbidKey,
  });

  final int id;
  final int sourceId;
  final String sourceKind;
  final String status;
  final int lib;
  final String dir;
  final bool hasAlbumArtistTag;
  final String baseArtistKey;
  final String baseTitleKey;
  final String? albumArtistKey;
  final String? albumTitleKey;
  final int? year;
  final String? mbidKey;

  bool get isR1Eligible =>
      lib == 1 &&
      status == TrackStatus.present &&
      sourceKind == SourceKind.local &&
      !hasAlbumArtistTag &&
      !isVaArtistKey(baseArtistKey) &&
      dir.isNotEmpty;

  bool get canRestoreBaseOwner =>
      !hasAlbumArtistTag && !isVaArtistKey(baseArtistKey);
}

typedef _TrackUpdate = ({int id, String artistKey, String titleKey});

String _dirOf(String relPath) {
  final slash = relPath.lastIndexOf('/');
  return slash < 0 ? '' : relPath.substring(0, slash);
}

/// Derives final `album_artist_key`, `album_title_key` and (for R1-affected
/// tracks) `track_album_artists` from the stored base keys and track columns.
///
/// Idempotent: always computes from `album_base_artist_key`,
/// `album_base_title_key`, and stored columns — never from previous final keys.
///
/// When [baseTitleKeys] is null, resolves every track with a non-null
/// `album_base_title_key`. When non-null, resolves only groups whose
/// `album_base_title_key` is in [baseTitleKeys].
Future<AlbumResolveResult> albumResolvePass(
  AppDatabase db, {
  AlbumGrouping grouping = AlbumGrouping.defaults,
  Set<String>? baseTitleKeys,
  ScanYield? yielder,
}) async {
  if (baseTitleKeys != null && baseTitleKeys.isEmpty) {
    return const AlbumResolveResult();
  }
  final pause = yielder ?? ScanYield();

  final trackUpdates = <_TrackUpdate>[];
  final ownerEntries = <TrackNamesEntry>[];

  if (baseTitleKeys == null) {
    final rows = await _loadAllTracks(db);
    await _resolveGrouped(
      db,
      rows,
      grouping,
      trackUpdates,
      ownerEntries,
      pause,
    );
  } else {
    final keys = baseTitleKeys.toList();
    for (var i = 0; i < keys.length; i += _titleChunk) {
      final end = i + _titleChunk > keys.length ? keys.length : i + _titleChunk;
      final rows = await _loadTracksForTitles(db, keys.sublist(i, end));
      await _resolveGrouped(
        db,
        rows,
        grouping,
        trackUpdates,
        ownerEntries,
        pause,
      );
      await pause.tick();
    }
  }

  if (trackUpdates.isEmpty && ownerEntries.isEmpty) {
    return const AlbumResolveResult();
  }

  for (var i = 0; i < trackUpdates.length; i += _writeChunk) {
    final end = i + _writeChunk > trackUpdates.length
        ? trackUpdates.length
        : i + _writeChunk;
    final chunk = trackUpdates.sublist(i, end);
    await db.transaction(() async {
      for (final u in chunk) {
        await db.customUpdate(
          'UPDATE tracks SET album_artist_key = ?1, album_title_key = ?2 '
          'WHERE id = ?3',
          variables: [
            Variable.withString(u.artistKey),
            Variable.withString(u.titleKey),
            Variable.withInt(u.id),
          ],
        );
      }
    });
    await pause.tick();
  }

  if (ownerEntries.isNotEmpty) {
    for (var i = 0; i < ownerEntries.length; i += _writeChunk) {
      final end = i + _writeChunk > ownerEntries.length
          ? ownerEntries.length
          : i + _writeChunk;
      final chunk = ownerEntries.sublist(i, end);
      await db.transaction(() async {
        await writeTrackNamesBatch(
          db,
          chunk,
          tables: const [TrackNameTable.albumArtists],
        );
      });
      await pause.tick();
    }
  }

  final notify = <TableUpdate>{
    if (trackUpdates.isNotEmpty) const TableUpdate('tracks'),
    if (ownerEntries.isNotEmpty) const TableUpdate('track_album_artists'),
  };
  if (notify.isNotEmpty) db.notifyUpdates(notify);

  return AlbumResolveResult(
    tracksUpdated: trackUpdates.length,
    ownersUpdated: ownerEntries.length,
  );
}

const _selectCols =
    'SELECT t.id, t.source_id, s.kind AS source_kind, t.status, t.lib, '
    't.rel_path, t.album_artist, t.album_base_artist_key, '
    't.album_base_title_key, t.album_artist_key, t.album_title_key, '
    't.year, t.mb_album_id '
    'FROM tracks t JOIN sources s ON s.id = t.source_id ';

Future<List<_TrackRow>> _loadAllTracks(AppDatabase db) async {
  final rows = await db
      .customSelect(
        '$_selectCols WHERE t.album_base_title_key IS NOT NULL '
        'ORDER BY t.album_base_title_key, t.id',
        readsFrom: {db.tracks, db.sources},
      )
      .get();
  return [for (final r in rows) _parseRow(r)];
}

Future<List<_TrackRow>> _loadTracksForTitles(
  AppDatabase db,
  List<String> titles,
) async {
  final placeholders = List.filled(titles.length, '?').join(', ');
  final rows = await db
      .customSelect(
        '$_selectCols WHERE t.album_base_title_key IN ($placeholders) '
        'ORDER BY t.album_base_title_key, t.id',
        variables: [for (final t in titles) Variable.withString(t)],
        readsFrom: {db.tracks, db.sources},
      )
      .get();
  return [for (final r in rows) _parseRow(r)];
}

_TrackRow _parseRow(QueryRow r) {
  final rawAlbumArtist = r.readNullable<String>('album_artist');
  final rawMbid = r.readNullable<String>('mb_album_id');
  final mbid = rawMbid == null ? null : groupKey(rawMbid);
  return _TrackRow(
    id: r.read<int>('id'),
    sourceId: r.read<int>('source_id'),
    sourceKind: r.read<String>('source_kind'),
    status: r.read<String>('status'),
    lib: r.read<int>('lib'),
    dir: _dirOf(r.read<String>('rel_path')),
    hasAlbumArtistTag:
        rawAlbumArtist != null && rawAlbumArtist.trim().isNotEmpty,
    baseArtistKey: r.readNullable<String>('album_base_artist_key') ?? '',
    baseTitleKey: r.read<String>('album_base_title_key'),
    albumArtistKey: r.readNullable<String>('album_artist_key'),
    albumTitleKey: r.readNullable<String>('album_title_key'),
    year: r.readNullable<int>('year'),
    mbidKey: mbid == null || mbid.isEmpty ? null : mbid,
  );
}

Future<void> _resolveGrouped(
  AppDatabase db,
  List<_TrackRow> sortedRows,
  AlbumGrouping grouping,
  List<_TrackUpdate> trackUpdates,
  List<TrackNamesEntry> ownerEntries,
  ScanYield pause,
) async {
  if (sortedRows.isEmpty) return;

  // Slice into contiguous groups by baseTitleKey (already sorted by SQL).
  final groups = <List<_TrackRow>>[];
  var start = 0;
  for (var i = 1; i <= sortedRows.length; i++) {
    if (i == sortedRows.length ||
        sortedRows[i].baseTitleKey != sortedRows[start].baseTitleKey) {
      groups.add(sortedRows.sublist(start, i));
      start = i;
    }
  }

  // First pass: find all track ids whose `track_artists` we need to inspect
  // (R1 candidate subgroups with >= 2 distinct baseArtistKeys, plus any
  // R1-eligible track whose previous final artist key differed from its base
  // key so we can restore its base owner if R1 no longer applies).
  final needArtists = <int>{};
  final r1SubgroupsByGroup = <int, List<List<_TrackRow>>>{};
  for (var g = 0; g < groups.length; g++) {
    final group = groups[g];
    if (grouping.byAlbumArtist) {
      final byDir = <(int, String), List<_TrackRow>>{};
      for (final t in group) {
        if (t.isR1Eligible) {
          (byDir[(t.sourceId, t.dir)] ??= []).add(t);
        }
      }
      final candidates = <List<_TrackRow>>[];
      for (final sub in byDir.values) {
        if (sub.length > albumResolveMaxFolderTracks) continue;
        final firstKey = sub.first.baseArtistKey;
        var multi = false;
        for (var i = 1; i < sub.length; i++) {
          if (sub[i].baseArtistKey != firstKey) {
            multi = true;
            break;
          }
        }
        if (multi) {
          candidates.add(sub);
          for (final t in sub) {
            needArtists.add(t.id);
          }
        }
      }
      if (candidates.isNotEmpty) r1SubgroupsByGroup[g] = candidates;
    }
    for (final t in group) {
      if (t.canRestoreBaseOwner && t.albumArtistKey != t.baseArtistKey) {
        needArtists.add(t.id);
      }
    }
  }

  final artistsByTrack = needArtists.isEmpty
      ? const <int, List<TrackName>>{}
      : await _loadTrackArtists(db, needArtists.toList());

  for (var g = 0; g < groups.length; g++) {
    final group = groups[g];
    final finalArtist = <int, String>{
      for (final t in group) t.id: t.baseArtistKey,
    };
    final r1Owners = <int, List<TrackName>>{};

    // R1: folder-based grouping for untagged local present library tracks.
    final candidates = r1SubgroupsByGroup[g];
    if (candidates != null) {
      for (final sub in candidates) {
        final common = _findSingleCommonArtist(sub, artistsByTrack);
        if (common != null) {
          for (final t in sub) {
            finalArtist[t.id] = common.key;
            r1Owners[t.id] = [common];
          }
        } else {
          final va = vaArtistKey(
            vaAlbumScope(sub.first.sourceId, sub.first.dir),
          );
          for (final t in sub) {
            finalArtist[t.id] = va;
            r1Owners[t.id] = const [];
          }
        }
      }
    }

    // VA from tag or compilation (3b.2): add folder scope so different folders
    // stay separate albums (D3).
    for (final t in group) {
      if (isVaArtistKey(t.baseArtistKey)) {
        finalArtist[t.id] = vaArtistKey(vaAlbumScope(t.sourceId, t.dir));
      }
    }

    // byAlbumArtist off: collapse artist part to ''.
    if (!grouping.byAlbumArtist) {
      for (final t in group) {
        finalArtist[t.id] = '';
      }
    }

    // R2: within each (finalArtist, baseTitleKey), if every visible track has
    // an mb_album_id and there are >= 2 distinct ids, append \u001Fm<mbid>.
    final byFinalArtist = <String, List<_TrackRow>>{};
    for (final t in group) {
      (byFinalArtist[finalArtist[t.id]!] ??= []).add(t);
    }
    final r2Applies = <String>{};
    for (final entry in byFinalArtist.entries) {
      final visible = [
        for (final t in entry.value)
          if (t.lib == 1) t,
      ];
      if (visible.length < 2) continue;
      final mbids = <String>{};
      var allHaveMbid = true;
      for (final t in visible) {
        final m = t.mbidKey;
        if (m == null) {
          allHaveMbid = false;
          break;
        }
        mbids.add(m);
      }
      if (allHaveMbid && mbids.length >= 2) {
        r2Applies.add(entry.key);
      }
    }

    // Compute final title key (with byYear and R2 mbid) and collect diffs.
    for (final t in group) {
      final aKey = finalArtist[t.id]!;
      final useMbid = r2Applies.contains(aKey) ? t.mbidKey : null;
      final tKey = albumTitleKeyWith(
        baseTitleKey: t.baseTitleKey,
        byYear: grouping.byYear,
        year: t.year,
        mbAlbumId: useMbid,
      );
      if (t.albumArtistKey != aKey || t.albumTitleKey != tKey) {
        trackUpdates.add((id: t.id, artistKey: aKey, titleKey: tKey));
      }
      if (t.albumArtistKey != aKey) {
        if (r1Owners.containsKey(t.id)) {
          ownerEntries.add((
            trackId: t.id,
            names: TrackNames({TrackNameTable.albumArtists: r1Owners[t.id]!}),
            fresh: false,
          ));
        } else if (t.canRestoreBaseOwner &&
            t.albumArtistKey != t.baseArtistKey) {
          // Previously overridden by R1 (or byAlbumArtist off), now reverting:
          // ensure track_album_artists matches the first track artist.
          final artists = artistsByTrack[t.id] ?? const <TrackName>[];
          ownerEntries.add((
            trackId: t.id,
            names: TrackNames({
              TrackNameTable.albumArtists: artists.take(1).toList(),
            }),
            fresh: false,
          ));
        }
      }
    }
    if (g % 500 == 499) await pause.tick();
  }
}

/// Returns the single artist present in `track_artists` of every track in
/// [sub], or null when none (or more than one) is common to all tracks.
TrackName? _findSingleCommonArtist(
  List<_TrackRow> sub,
  Map<int, List<TrackName>> artistsByTrack,
) {
  final first = artistsByTrack[sub.first.id];
  if (first == null || first.isEmpty) return null;
  final common = <String>{for (final a in first) a.key};
  for (var i = 1; i < sub.length; i++) {
    final list = artistsByTrack[sub[i].id];
    if (list == null || list.isEmpty) return null;
    final keys = {for (final a in list) a.key};
    common.retainAll(keys);
    if (common.isEmpty) return null;
  }
  if (common.length != 1) return null;
  final key = common.single;
  return first.firstWhere((a) => a.key == key);
}

Future<Map<int, List<TrackName>>> _loadTrackArtists(
  AppDatabase db,
  List<int> ids,
) async {
  final out = <int, List<TrackName>>{};
  for (var i = 0; i < ids.length; i += _artistIdChunk) {
    final end = i + _artistIdChunk > ids.length
        ? ids.length
        : i + _artistIdChunk;
    final part = ids.sublist(i, end);
    final rows = await db
        .customSelect(
          'SELECT track_id, artist_key, artist_name FROM track_artists '
          'WHERE track_id IN (${List.filled(part.length, '?').join(', ')}) '
          'ORDER BY track_id, position',
          variables: [for (final id in part) Variable.withInt(id)],
          readsFrom: {db.trackArtists},
        )
        .get();
    for (final r in rows) {
      (out[r.read<int>('track_id')] ??= []).add((
        key: r.read<String>('artist_key'),
        name: r.read<String>('artist_name'),
      ));
    }
  }
  return out;
}
