import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show QueryRow, Value, Variable;

import '../../../database/database.dart' hide TrackEdits;
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/scan/album_grouping.dart';
import '../../domain/tags/track_edit_op.dart';
import '../../domain/tags/track_edits.dart';
import '../scan/album_resolve_pass.dart';
import 'track_rebuilder.dart';

/// One song of a save, after its row was rebuilt.
class EditedSong {
  const EditedSong({
    required this.tags,
    required this.rebuilder,
    required this.base,
    required this.source,
    required this.albumId,
    required this.saveAlbumId,
  });

  /// The row as it was before the save.
  final StoredTags tags;
  final TrackRebuilder rebuilder;
  final TrackSource base;

  /// The recorded original values; null while unknown.
  final TrackSource? source;

  /// The override the row was rebuilt with ([TrackEdits.albumId]).
  final String? albumId;
  final Future<void> Function(String? albumId) saveAlbumId;
}

/// Gives the album id override to the songs a save moved to another album
/// name, so that they join an album of that name instead of staying apart by
/// their own id, or pulling its albums together for lack of one. Runs inside
/// the save's transaction, before the albums are grouped.
///
/// Throws [TrackEditNeedsAlbum] when [choices] must say which album.
Future<void> assignAlbumIds(
  AppDatabase db,
  List<EditedSong> songs, {
  required AlbumGrouping grouping,
  required Set<String> titles,
  required Map<AlbumKey, AlbumKey?> choices,
  required int now,
}) async {
  Future<void> set(EditedSong s, String? albumId) async {
    final column = albumId ?? s.base.mbAlbumId?.trim();
    await (db.update(
      db.tracks,
    )..where((t) => t.id.equals(s.tags.track.id))).write(
      TracksCompanion(
        mbAlbumId: Value(column == null || column.isEmpty ? null : column),
      ),
    );
    if (albumId != s.albumId) await s.saveAlbumId(albumId);
  }

  final saved = {for (final s in songs) s.tags.track.id: s};
  final rebuilt = await _rows(db, 'id', saved.keys);
  final moved = <EditedSong>[];
  for (final row in rebuilt) {
    final s = saved[row.read<int>('id')]!;
    final base = (
      row.readNullable<String>('album_base_artist_key'),
      row.readNullable<String>('album_base_title_key'),
    );
    final old = s.tags.track;
    if (base == (old.albumBaseArtistKey, old.albumBaseTitleKey)) continue;
    final original = switch (s.source) {
      final source? => s.rebuilder.albumBaseKeys(s.tags, source),
      null => null,
    };
    if (base.$2 == null || base == original) {
      await set(s, null);
    } else {
      moved.add(s);
    }
  }
  if (moved.isEmpty) return;

  final movedIds = {for (final s in moved) s.tags.track.id};
  // The other songs of those names, still under the keys they had.
  final others = {
    for (final r in await _rows(db, 'album_base_title_key', titles))
      if (!saved.containsKey(r.read<int>('id')) && r.read<int>('lib') == 1)
        r.read<int>('id'): r,
  };
  // With an id nobody else has, the moved songs leave the other albums of the
  // name split as they are without them.
  final apart = '${appAlbumIdPrefix}apart';
  await (db.update(db.tracks)..where((t) => t.id.isIn(movedIds))).write(
    TracksCompanion(mbAlbumId: Value(apart)),
  );
  await albumResolvePass(db, grouping: grouping, baseTitleKeys: titles);
  final grouped = await _rows(db, 'album_base_title_key', titles);

  String prefixOf(QueryRow r) => albumTitleKeyWith(
    baseTitleKey: r.read<String>('album_base_title_key'),
    byYear: grouping.byYear,
    year: r.readNullable<int>('year'),
  );
  AlbumKey targetOf(QueryRow r) =>
      AlbumKey(r.read<String>('album_artist_key'), prefixOf(r));
  final targets = <AlbumKey, List<EditedSong>>{};
  for (final r in grouped) {
    final id = r.read<int>('id');
    if (movedIds.contains(id)) (targets[targetOf(r)] ??= []).add(saved[id]!);
  }

  final questions = <AlbumQuestion>[];
  final assigned = <(EditedSong, String?)>[];
  for (final MapEntry(key: target, value: members) in targets.entries) {
    final albums = <String, List<QueryRow>>{};
    for (final r in grouped) {
      final other = others[r.read<int>('id')];
      if (other == null ||
          r.read<String>('album_artist_key') != target.artistKey) {
        continue;
      }
      final title = r.read<String>('album_title_key');
      if (title == target.titleKey ||
          title.startsWith('${target.titleKey}${albumKeySeparator}m')) {
        (albums[title] ??= []).add(other);
      }
    }
    final candidates = {
      for (final rows in albums.values) _keyOf(rows.first): rows,
    };
    final answered = choices.containsKey(target);
    final chosen = choices[target];
    if (answered && chosen == null) {
      final own = '$appAlbumIdPrefix$now-${members.first.tags.track.uid}';
      assigned.addAll([for (final s in members) (s, own)]);
    } else if (answered && candidates.containsKey(chosen)) {
      final id = _albumIdOf(candidates[chosen]!);
      assigned.addAll([for (final s in members) (s, id)]);
    } else if (answered || candidates.length > 1) {
      questions.add(
        AlbumQuestion(
          target: target,
          trackIds: [for (final s in members) TrackId(s.tags.track.id)],
          candidates: [
            for (final e in candidates.entries)
              await _candidate(db, e.key, e.value),
          ],
        ),
      );
    } else if (candidates.length == 1) {
      final id = _albumIdOf(candidates.values.single);
      assigned.addAll([for (final s in members) (s, id)]);
    } else {
      // A new album: every saved song going there, moved or not.
      final all = [
        for (final r in grouped)
          if (saved[r.read<int>('id')] case final s?
              when r.read<int>('lib') == 1 && targetOf(r) == target)
            (s, r),
      ];
      final ids = {
        for (final (s, r) in all)
          if (movedIds.contains(s.tags.track.id))
            ?_idKey(s.base.mbAlbumId)
          else
            ?_idKey(r.readNullable<String>('mb_album_id')),
      };
      if (ids.length > 1) {
        assigned.addAll([for (final (s, _) in all) (s, '')]);
      } else {
        assigned.addAll([for (final s in members) (s, null)]);
      }
    }
  }
  if (questions.isNotEmpty) throw TrackEditNeedsAlbum(questions);
  for (final (s, albumId) in assigned) {
    await set(s, albumId);
  }
}

Future<List<QueryRow>> _rows(
  AppDatabase db,
  String column,
  Iterable<Object> values,
) async => [
  for (final part in values.slices(500))
    ...await db
        .customSelect(
          'SELECT id, lib, album, album_artist, album_artist_key, '
          'album_title_key, album_base_artist_key, album_base_title_key, '
          'year, duration_ms, cover_key, mb_album_id, dup_hidden FROM tracks '
          'WHERE $column IN (${List.filled(part.length, '?').join(', ')}) '
          'ORDER BY id',
          variables: [for (final v in part) Variable<Object>(v)],
        )
        .get(),
];

AlbumKey _keyOf(QueryRow r) => AlbumKey(
  r.readNullable<String>('album_artist_key') ?? '',
  r.read<String>('album_title_key'),
);

String? _idKey(String? id) {
  final key = id == null ? '' : groupKey(id);
  return key.isEmpty ? null : key;
}

/// The id every song of an album has, else none.
String _albumIdOf(List<QueryRow> rows) {
  final ids = {
    for (final r in rows) _idKey(r.readNullable<String>('mb_album_id')),
  };
  return ids.length == 1 && ids.single != null
      ? rows.first.read<String>('mb_album_id')
      : '';
}

Future<AlbumCandidate> _candidate(
  AppDatabase db,
  AlbumKey key,
  List<QueryRow> rows,
) async {
  // Hidden duplicates are not on the album page.
  final shown = [
    for (final r in rows)
      if (r.read<int>('dup_hidden') == 0) r,
  ];
  if (shown.isNotEmpty) rows = shown;
  final first = rows.first;
  final id = first.read<int>('id');
  final owners = await readTrackNames(db, TrackNameTable.albumArtists, [id]);
  final cover = rows.firstWhereOrNull(
    (r) => r.readNullable<String>('cover_key') != null,
  );
  return AlbumCandidate(
    key: key,
    title: first.read<String>('album'),
    artist: isVaArtistKey(key.artistKey)
        ? null
        : first.readNullable<String>('album_artist') ??
              owners[id]?.firstOrNull?.name,
    year: rows.map((r) => r.readNullable<int>('year')).nonNulls.firstOrNull,
    trackCount: rows.length,
    duration: Duration(
      milliseconds: rows
          .map((r) => r.readNullable<int>('duration_ms') ?? 0)
          .sum,
    ),
    coverTrackId: TrackId((cover ?? first).read<int>('id')),
    coverKey: cover?.readNullable<String>('cover_key'),
  );
}
