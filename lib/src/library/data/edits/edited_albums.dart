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
    required this.originalAlbumId,
    required this.source,
    required this.decidesAlbum,
    required this.albumId,
    required this.saveAlbumId,
  });

  /// The row as it was before the save.
  final StoredTags tags;
  final TrackRebuilder rebuilder;

  /// The album id of the tags themselves; null when they have none or it was
  /// never recorded.
  final String? originalAlbumId;

  /// The recorded original values; null while unknown.
  final TrackSource? source;

  /// Whether the edits still hold a field that decides the album.
  final bool decidesAlbum;

  /// The override the row was rebuilt with ([TrackEdits.albumId]).
  final String? albumId;
  final Future<void> Function(String? albumId) saveAlbumId;
}

/// Gives the album id override to the songs a save moved to another album
/// (final artist, title and, when grouping by year, the year), so that they
/// join the one there instead of staying apart by their own id, or pulling its
/// albums together for lack of one. Runs inside the save's transaction, before
/// the albums are grouped.
///
/// Throws [TrackEditNeedsAlbum] when [choices] must say which album.
Future<void> assignAlbumIds(
  AppDatabase db,
  List<EditedSong> songs, {
  required AlbumGrouping grouping,
  required Set<String> titles,
  required Map<AlbumKey, String?> choices,
  required int now,
}) async {
  Future<void> set(EditedSong s, String? albumId) async {
    final column = albumId ?? s.originalAlbumId?.trim();
    await (db.update(
      db.tracks,
    )..where((t) => t.id.equals(s.tags.track.id))).write(
      TracksCompanion(
        mbAlbumId: Value(column == null || column.isEmpty ? null : column),
      ),
    );
    if (albumId != s.albumId) await s.saveAlbumId(albumId);
  }

  AlbumKey targetOf(String artistKey, String baseTitleKey, int? year) =>
      AlbumKey(
        artistKey,
        albumTitleKeyWith(
          baseTitleKey: baseTitleKey,
          byYear: grouping.byYear,
          year: year,
        ),
      );
  AlbumKey? oldTargetOf(Track old) => switch (old.albumBaseTitleKey) {
    final title? => targetOf(old.albumArtistKey ?? '', title, old.year),
    null => null,
  };

  // Songs whose album may have changed; the others are left alone.
  final saved = {for (final s in songs) s.tags.track.id: s};
  final suspects = [
    for (final row in await _rows(db, 'id', saved.keys))
      if (saved[row.read<int>('id')]!.tags.track case final old
          when row.readNullable<String>('album_base_artist_key') !=
                  old.albumBaseArtistKey ||
              row.readNullable<String>('album_base_title_key') !=
                  old.albumBaseTitleKey ||
              row.readNullable<String>('artist') != old.artist ||
              row.readNullable<String>('album_artist') != old.albumArtist ||
              (grouping.byYear && row.readNullable<int>('year') != old.year))
        row.read<int>('id'),
  ];
  if (suspects.isEmpty) return;

  // The keys the albums had, to find their covers with.
  final oldKeys = {
    for (final r in await _rows(db, 'album_base_title_key', titles))
      if (!saved.containsKey(r.read<int>('id'))) r.read<int>('id'): _keyOf(r),
    for (final s in songs)
      s.tags.track.id: AlbumKey(
        s.tags.track.albumArtistKey ?? '',
        s.tags.track.albumTitleKey ?? '',
      ),
  };
  // Only the pass knows the final artist of each song.
  await albumResolvePass(db, grouping: grouping, baseTitleKeys: titles);
  final changing = <int>{};
  final moved = <EditedSong>[];
  for (final row in await _rows(db, 'id', suspects)) {
    final s = saved[row.read<int>('id')]!;
    final title = row.readNullable<String>('album_base_title_key');
    final target = title == null
        ? null
        : targetOf(
            row.read<String>('album_artist_key'),
            title,
            row.readNullable<int>('year'),
          );
    if (target == oldTargetOf(s.tags.track)) continue;
    changing.add(s.tags.track.id);
    // Back on the original album: its own id again. An artist key the pass
    // chose does not come from the song's tags; any other must be the original
    // one, with an album artist tag only if the original had it.
    var original = false;
    if (s.source case final source?) {
      final (baseArtist, baseTitle) = s.rebuilder.albumBaseKeys(s.tags, source);
      final artist = row.readNullable<String>('album_base_artist_key');
      original =
          baseTitle == title &&
          (!grouping.byYear || source.year == row.readNullable<int>('year')) &&
          (row.read<String>('album_artist_key') != artist ||
              baseArtist == artist &&
                  source.albumArtists.isEmpty ==
                      (row.readNullable<String>('album_artist') == null));
    }
    if (target == null || !s.decidesAlbum || original) {
      await set(s, null);
    } else {
      moved.add(s);
    }
  }
  if (moved.isEmpty) return;

  final movedIds = {for (final s in moved) s.tags.track.id};
  // With an id nobody else has, the moved songs leave the other albums of the
  // name split as they are without them.
  final apart = '${appAlbumIdPrefix}apart';
  await (db.update(db.tracks)..where((t) => t.id.isIn(movedIds))).write(
    TracksCompanion(mbAlbumId: Value(apart)),
  );
  await albumResolvePass(db, grouping: grouping, baseTitleKeys: titles);
  final grouped = await _rows(db, 'album_base_title_key', titles);

  final targets = <(AlbumKey, String), List<EditedSong>>{};
  // The shown songs that stay, by final artist and title.
  final staying = <(String, String), List<QueryRow>>{};
  // The ids of all shown songs that do not move, those going back included.
  final unmovedIds = <(String, String), List<String?>>{};
  for (final r in grouped) {
    final id = r.read<int>('id');
    final artist = r.read<String>('album_artist_key');
    final title = r.read<String>('album_base_title_key');
    if (movedIds.contains(id)) {
      final target = targetOf(artist, title, r.readNullable<int>('year'));
      (targets[(target, title)] ??= []).add(saved[id]!);
    } else if (r.read<int>('lib') == 1) {
      (unmovedIds[(artist, title)] ??= []).add(
        _idKey(r.readNullable<String>('mb_album_id')),
      );
      if (!changing.contains(id)) {
        (staying[(artist, title)] ??= []).add(r);
      }
    }
  }

  final questions = <AlbumQuestion>[];
  final assigned = <(EditedSong, String?)>[];
  for (final MapEntry(key: (target, title), value: members)
      in targets.entries) {
    final others = staying[(target.artistKey, title)] ?? const [];
    final albums = <String, List<QueryRow>>{};
    for (final r in others) {
      final key = r.read<String>('album_title_key');
      if (key == target.titleKey ||
          key.startsWith('${target.titleKey}${albumKeySeparator}m')) {
        (albums[key] ??= []).add(r);
      }
    }
    String ownId() => '$appAlbumIdPrefix$now-${members.first.tags.track.uid}';
    void assign(String? id) =>
        assigned.addAll([for (final s in members) (s, id)]);
    final answered = choices.containsKey(target);
    final chosen = choices[target];
    // By id: the key an album had can pass to another one between the question
    // and its answer.
    final picked = chosen == null
        ? null
        : albums.values.firstWhereOrNull(
            (rows) => _idKey(_albumIdOf(rows)) == _idKey(chosen),
          );
    if (answered && chosen == null) {
      assign(ownId());
    } else if (picked != null) {
      assign(_albumIdOf(picked));
    } else if (answered || albums.length > 1) {
      questions.add(
        AlbumQuestion(
          target: target,
          trackIds: [for (final s in members) TrackId(s.tags.track.id)],
          candidates: [
            // Named by the key the album had, which finds its cover.
            for (final rows in albums.values)
              await _candidate(db, oldKeys[rows.first.read<int>('id')]!, rows),
          ],
        ),
      );
    } else if (albums.length == 1) {
      assign(_albumIdOf(albums.values.single));
    } else {
      // A new album.
      final ids = {for (final s in members) ?_idKey(s.originalAlbumId)};
      final otherIds = unmovedIds[(target.artistKey, title)] ?? const [];
      // A song without an id would pull the albums of the name in other years,
      // split by theirs, back together.
      final split = !otherIds.contains(null) && otherIds.toSet().length > 1;
      final shareOne =
          ids.length == 1 &&
          members.every((s) => _idKey(s.originalAlbumId) != null);
      assign(
        split && !shareOne
            ? ownId()
            : ids.length > 1
            ? ''
            : null,
      );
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
          'SELECT id, lib, artist, album, album_artist, album_artist_key, '
          'album_title_key, album_base_artist_key, album_base_title_key, '
          'year, duration_ms, cover_key, mb_album_id FROM tracks '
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
  final first = rows.first;
  final id = first.read<int>('id');
  final owners = await readTrackNames(db, TrackNameTable.albumArtists, [id]);
  final cover = rows.firstWhereOrNull(
    (r) => r.readNullable<String>('cover_key') != null,
  );
  return AlbumCandidate(
    key: key,
    albumId: _albumIdOf(rows),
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
