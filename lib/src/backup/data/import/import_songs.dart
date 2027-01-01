import '../../../foundation/undo_break.dart';

import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../database/exclusion_sql.dart';
import '../../../database/playlist_entry_sql.dart' show jsonList;
import '../../../library/data/scan/track_row_builder.dart';
import '../../../library/domain/scan/read_rules.dart';
import '../../../library/domain/scan/tag_read.dart';
import '../../../media/domain/library_keys.dart';
import '../../../online/domain/tracks/cover_rule.dart';
import 'import_matching.dart';
import 'import_session.dart';

/// Names of a backup are already apart: nothing splits them again.
final _asWritten = LibraryReadRules(
  separators: const [],
  keepWhole: const [],
  genreSeparators: const [],
  genreKeepWhole: const [],
);

const _lists = ['artists', 'album_artists', 'composers', 'genres'];

const _columns = [
  'album_artist',
  'genre',
  'composer',
  'language',
  'language_detected',
  'title_sort',
  'artist_sort',
  'album_sort',
  'track_no',
  'track_total',
  'disc_no',
  'disc_total',
  'year',
  'compilation',
  'release_type',
  'mb_album_id',
  'bitrate',
  'sample_rate',
  'bit_depth',
  'channels',
  'codec',
  'cover_url',
  'web_url',
  'added_at',
  'status',
  'missing_since',
  'raw_names',
];

class _New {
  _New(this.line, this.status, this.missingSince);

  final QueryRow line;
  final String status;
  final int? missingSince;
}

/// The status a song line is created with, or null to wait for a scan.
String? _statusFor(ImportSession s, QueryRow line) {
  final status = line.read<String>('status');
  final kind = line.read<String>('kind');
  final gone = status == TrackStatus.missing || status == TrackStatus.hidden;
  // No scan will come for a removed source.
  if (line.read<int>('removed') == 1) {
    if (undoBreak == 11) return null;
    // Its file may still be found under another music folder.
    if (kind == SourceKind.local && !s.foldersScanned && undoBreak != 35) {
      return null;
    }
    return status == TrackStatus.remote ? status : TrackStatus.hidden;
  }
  if (kind == SourceKind.plugin) return TrackStatus.remote;
  if (SourceKind.isCloud(kind)) {
    return status == TrackStatus.remote ? status : null;
  }
  if (!gone || (!s.foldersScanned && undoBreak != 13) || undoBreak == 12) {
    return null;
  }
  // A scan skips an excluded folder and a folder turned off.
  return line.read<int>('covered') == 1 ||
          (line.read<int>('enabled') == 0 && undoBreak != 36)
      ? TrackStatus.hidden
      : TrackStatus.missing;
}

/// Creates the songs of `restore_batch` that matched nothing and that no scan
/// will bring.
Future<void> createSongs(ImportSession s) async {
  final found = await s.rows(
    'SELECT b.n, b.source_uid, b.locator, b.rel_path, b.size_bytes, '
    'b.duration_ms, b.title, b.artist, b.album, '
    '${_columns.map((c) => "json_extract(b.line, '\$.$c') AS $c").join(', ')}, '
    's.source_id, s.device_uid, s.kind, s.removed, s.enabled, '
    '${liveExclusionCovers('s.source_id', 'b.locator')} AS covered '
    'FROM restore_batch AS b '
    'JOIN restore_source AS s ON s.uid = b.source_uid '
    'WHERE s.source_id IS NOT NULL '
    'AND b.uid NOT IN (SELECT uid FROM restore_map) ORDER BY b.n',
  );
  // One song per place, however many lines name it.
  final bySource = <int, Map<String, _New>>{};
  for (final line in found) {
    final status = _statusFor(s, line);
    if (status == null) continue;
    final gone = status == TrackStatus.missing || status == TrackStatus.hidden;
    (bySource[line.read<int>('source_id')] ??= {}).putIfAbsent(
      line.read<String>('locator'),
      () => _New(
        line,
        status,
        gone ? line.readNullable<int>('missing_since') ?? s.now : null,
      ),
    );
  }
  if (bySource.isEmpty) return;

  final names = await _readLists(s);
  final rows = <TracksCompanion>[];
  final written = <(int, String, TrackNames)>[];
  for (final songs in bySource.values) {
    final first = songs.values.first.line;
    final uids = undoBreak == 14
        ? {
            for (final path in songs.keys)
              path: trackUid(first.read<String>('device_uid'), path),
          }
        : await allocateTrackUids(
            s.db,
            first.read<String>('device_uid'),
            songs.keys,
            local: first.read<String>('kind') == SourceKind.local,
          );
    for (final MapEntry(key: locator, value: song) in songs.entries) {
      final n = song.line.read<int>('n');
      final (row, trackNames) = _build(
        s,
        song,
        uids[locator]!,
        names[n] ?? const {},
      );
      rows.add(row);
      written.add((n, uids[locator]!, trackNames));
      if (row.albumBaseTitleKey.value case final String title) {
        s.albumTitles.add(title);
      }
    }
  }
  await s.db.batch((b) => b.insertAll(s.db.tracks, rows));
  s.songs += rows.length;

  final ids = {
    for (final row in await s.rows(
      'SELECT id, uid FROM tracks '
      'WHERE uid IN (SELECT value FROM json_each(?))',
      [jsonList(written.map((w) => w.$2)).value],
    ))
      row.read<String>('uid'): row.read<int>('id'),
  };
  await writeTrackNamesBatch(s.db, [
    for (final (_, uid, trackNames) in written)
      (trackId: ids[uid]!, names: trackNames, fresh: true),
  ]);
  await s.run('DELETE FROM restore_new');
  await s.db.batch((b) {
    for (final (n, uid, _) in written) {
      b.customStatement('INSERT INTO restore_new VALUES (?, ?)', [n, ids[uid]]);
    }
  });
  await s.run(
    'INSERT INTO track_details (track_id, comment, extra_tags) '
    "SELECT w.track_id, json_extract(b.line, '\$.comment'), "
    "CASE WHEN json_extract(b.line, '\$.extra_tags') IS NOT NULL "
    "OR json_extract(b.line, '\$.online') IS NOT NULL THEN json_patch("
    "coalesce(json_extract(b.line, '\$.extra_tags'), '{}'), "
    "json_object('v', 1, 'online', json_extract(b.line, '\$.online'))) END "
    'FROM restore_new AS w JOIN restore_batch AS b ON b.n = w.n '
    "WHERE json_extract(b.line, '\$.comment') IS NOT NULL "
    "OR json_extract(b.line, '\$.extra_tags') IS NOT NULL "
    "OR json_extract(b.line, '\$.online') IS NOT NULL",
  );
  // Lines that name a place just filled.
  await matchSameSongs(s);
}

/// Line number to list field to its names, in order.
Future<Map<int, Map<String, List<String>>>> _readLists(ImportSession s) async {
  final out = <int, Map<String, List<String>>>{};
  for (final field in _lists) {
    for (final row in await s.rows(
      'SELECT b.n, v.value AS name FROM restore_batch AS b, '
      "json_each(b.line, '\$.$field') AS v ORDER BY b.n, v.key",
    )) {
      ((out[row.read<int>('n')] ??= {})[field] ??= []).add(
        row.read<String>('name'),
      );
    }
  }
  return out;
}

(TracksCompanion, TrackNames) _build(
  ImportSession s,
  _New song,
  String uid,
  Map<String, List<String>> lists,
) {
  final line = song.line;
  String? text(String name) => line.readNullable<String>(name);
  int? number(String name) => line.readNullable<int>(name);
  final raw = number('raw_names') == 1;
  final artists = lists['artists'] ?? const <String>[];
  final albumArtist = text('album_artist');
  final compilation = switch (number('compilation')) {
    null => null,
    final value => value == 1,
  };
  final locator = line.read<String>('locator');
  final built = buildSnapshotRow(
    uid: uid,
    sourceId: line.read<int>('source_id'),
    sourceUid: line.read<String>('device_uid'),
    locator: locator,
    relPath: line.read<String>('rel_path'),
    mtimeMs: null,
    sizeBytes: number('size_bytes'),
    revision: null,
    read: TagRead(path: locator),
    now: s.now,
    // A scan of the file reads its tags again.
    tagsVersion: 0,
    readRules: (raw && undoBreak != 10) || undoBreak == 8
        ? s.readRules
        : _asWritten,
    overrideFields: TagFields(
      title: text('title'),
      artists: artists,
      album: text('album'),
      // No album artist: derived as from a file without the tag. A text
      // without a list is a Various Artists album.
      albumArtists: undoBreak == 91
          ? lists['album_artists'] ?? const []
          : albumArtist == null
          ? const []
          : lists['album_artists'] ?? [albumArtist],
      genres: lists['genres'] ?? const [],
      composers: lists['composers'] ?? const [],
      compilation: compilation,
    ),
  );
  // Covers of plugin songs load by their link, and only a link safe to keep.
  String? link(String name) => undoBreak == 15
      ? text(name)
      : line.read<String>('kind') == SourceKind.plugin
      ? persistableCoverUrl(
          text(name),
          typedHosts: const {},
          configValues: const [],
        )
      : null;
  final titleSort = text('title_sort');
  var row = built.row.copyWith(
    status: Value(song.status),
    missingSince: Value(song.missingSince),
    addedAt: Value(line.read<int>('added_at')),
    titleSort: titleSort == null || titleSort.isEmpty
        ? built.row.titleSort
        : Value(titleSort),
    artistSort: Value(text('artist_sort')),
    albumSort: Value(text('album_sort')),
    language: Value(text('language')),
    languageDetected: Value(number('language_detected') ?? 0),
    trackNo: Value(number('track_no')),
    trackTotal: Value(number('track_total')),
    discNo: Value(number('disc_no')),
    discTotal: Value(number('disc_total')),
    year: Value(number('year')),
    durationMs: Value(number('duration_ms')),
    bitrate: Value(number('bitrate')),
    sampleRate: Value(number('sample_rate')),
    bitDepth: Value(number('bit_depth')),
    channels: Value(number('channels')),
    codec: Value(undoBreak == 1 ? null : text('codec')),
    compilation: Value(compilation),
    releaseType: Value(text('release_type')),
    mbAlbumId: Value(text('mb_album_id')),
    coverUrl: Value(link('cover_url')),
    webUrl: Value(link('web_url')),
  );
  if (raw || undoBreak == 8) return (row, built.names);

  // The shown texts are the file's: a plugin may send "A & B".
  if (undoBreak != 92) {
    row = row.copyWith(
      artist: Value(text('artist')),
      albumArtist: Value(albumArtist),
      genre: Value(text('genre')),
      composer: Value(text('composer')),
    );
  }
  List<TrackName> named(String field) => [
    for (final name in lists[field] ?? const <String>[])
      if (groupKey(name) case final key when key.isNotEmpty)
        (key: key, name: name),
  ];
  return (
    row,
    TrackNames({
      TrackNameTable.artists: named('artists'),
      TrackNameTable.albumArtists: named('album_artists'),
      TrackNameTable.composers: named('composers'),
      TrackNameTable.genres: named('genres'),
    }),
  );
}
