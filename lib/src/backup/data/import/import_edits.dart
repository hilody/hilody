/// What the user set per song, and the folders they excluded or picked.
library;

import 'package:hilody/src/foundation/undo_break.dart';

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import '../../../lyrics/domain/reading/reading_prefs.dart';
import '../../domain/backup_format.dart';
import 'import_off.dart';
import 'import_session.dart';

/// The song of this device a line `x` names: `m` its match, `t` its row.
const songOfLine =
    'JOIN restore_map AS m ON m.uid = x.track '
    'JOIN tracks AS t ON t.id = m.track_id';

/// What the lyrics store refuses to keep (bytes of one text).
const _maxLyricsBytes = 1024 * 1024;

/// The rating and the lyrics offset each go by their own time. An exclusion has
/// none: it is added, but never to a song restored here ([unexcludedPart]), nor
/// to one found by its file name or tags: hiding the copy the user keeps is
/// worse than showing an excluded one again.
Future<void> importTrackUser(ImportSession s, String batch) async {
  final from = lines([
    'track',
    'rating',
    'rating_updated_at',
    'lyrics_offset_ms',
    'lyrics_offset_updated_at',
    'excluded_at',
  ]);
  // A value without a time is newer than no value, and than nothing else.
  for (final (column, time, unset) in const [
    ('rating', 'rating_updated_at', 'tracks.rating IS NULL'),
    (
      'lyrics_offset_ms',
      'lyrics_offset_updated_at',
      'tracks.lyrics_offset_ms = 0',
    ),
  ]) {
    s.songSettings += await s.write(
      'UPDATE tracks SET $column = w.value, $time = w.at, updated_at = ? '
      // `max` also picks the value of the newest of two lines of one song.
      'FROM (SELECT m.track_id, x.$column AS value, x.$time AS at, '
      'max(coalesce(x.$time, 0)) AS newest FROM $from AS x $songOfLine '
      'GROUP BY m.track_id) AS w '
      'WHERE tracks.id = w.track_id '
      // The later time of the same value is kept too: an older file must not
      // win afterwards.
      'AND (tracks.$column IS NOT w.value'
      '${undoBreak == 45 ? '' : ' OR w.at IS NOT NULL'}) '
      'AND (${undoBreak == 2 ? '1 OR ' : ''}w.newest > coalesce(tracks.$time, '
      'CASE WHEN $unset THEN -1 ELSE 0 END))',
      [s.now, batch],
    );
  }
  s.songSettings += await s.write(
    'UPDATE tracks SET excluded_at = w.at, updated_at = ? '
    'FROM (SELECT m.track_id, min(x.excluded_at) AS at '
    'FROM $from AS x $songOfLine WHERE x.excluded_at IS NOT NULL '
    '${undoBreak == 49 ? '' : 'AND m.claimed = 0 '}'
    'GROUP BY m.track_id) AS w '
    'WHERE tracks.id = w.track_id AND tracks.excluded_at IS NULL '
    "AND tracks.status <> '${TrackStatus.remote}' "
    'AND NOT EXISTS (SELECT 1 FROM restore_pending AS p '
    "WHERE p.part = '$unexcludedPart' AND p.row_key = tracks.uid)",
    [s.now, batch],
  );
}

/// A table with one row per song: the later change wins the row, its time too
/// when the values are the same.
Future<void> _keepLater(
  ImportSession s,
  String batch,
  String table, {
  required List<String> fields,
  Map<String, String> derived = const {},
  String join = '',
  String where = 'true',
  Map<String, String> merge = const {},
  String updates = 'true',
}) async {
  final columns = {for (final f in fields) f: 'x.$f', ...derived};
  s.songSettings += await s.write(
    'INSERT INTO $table (track_id, ${columns.keys.join(', ')}, updated_at) '
    'SELECT m.track_id, ${columns.values.join(', ')}, x.updated_at '
    'FROM ${lines(['track', 'updated_at', ...fields])} AS x $songOfLine $join '
    'WHERE $where ORDER BY x.n '
    'ON CONFLICT (track_id) DO UPDATE SET '
    '${[for (final c in columns.keys) '$c = ${merge[c] ?? 'excluded.$c'}'].join(', ')}, '
    'updated_at = excluded.updated_at '
    'WHERE ${undoBreak == 2 ? 'true' : 'excluded.updated_at > $table.updated_at'}'
    '${undoBreak == 46 ? ' AND (${[for (final c in columns.keys) 'excluded.$c IS NOT $table.$c'].join(' OR ')})' : ''}'
    ' AND $updates',
    [batch],
  );
}

Future<void> importSongSpeeds(ImportSession s, String batch) =>
    _keepLater(s, batch, 'song_speeds', fields: ['speed_pct']);

Future<void> importLyricsChoices(ImportSession s, String batch) => _keepLater(
  s,
  batch,
  'track_lyrics_choices',
  fields: ['mode'],
  updates: undoBreak == 75 ? 'true' : lyricsChoiceUpdates,
);

Future<void> importTranslationPrefs(ImportSession s, String batch) =>
    _keepLater(
      s,
      batch,
      'track_translation_prefs',
      fields: ['target_lang'],
      // No choice is no row; SQLite's length is what the column check counts.
      where: 'length(x.target_lang) BETWEEN 2 AND 7',
    );

/// Whether the waiting reading line `x.value` may be used. A file may come
/// from someone else, and one that reads a song by AI would have the app send
/// its lyrics to the plugin.
final notAiReading =
    "json_extract(x.value, '\$.source') IS NOT "
    "'${ReadingSourceMode.aiPlugin.name}'";

/// No file chooses the AI plugin of a song: the one chosen here stays.
Future<void> importReadingPrefs(ImportSession s, String batch) {
  final style = undoBreak == 79 ? 'x.style' : fileReadingStyle(s.settings);
  return _keepLater(
    s,
    batch,
    'track_reading_prefs',
    fields: ['enabled', 'style', 'source'],
    derived: {
      'style': style,
      if (undoBreak == 52) ...{
        'ai_plugin': "'ai'",
        'ai_plugin_installed_at': '77',
      },
    },
    where:
        'coalesce(x.enabled, $style, x.source) IS NOT NULL AND '
        "${undoBreak == 50 ? '1 OR ' : ''}"
        "x.source IS NOT '${ReadingSourceMode.aiPlugin.name}'",
    merge: {
      ...readingMerge,
      if (undoBreak == 76) 'enabled': 'excluded.enabled',
      if (undoBreak == 77) 'style': 'excluded.style',
      if (undoBreak == 78) 'source': 'excluded.source',
    },
  );
}

Future<void> importLyricsPins(ImportSession s, String batch) async {
  // The uid of a kept copy is made from the song as this device knows it.
  await s.run('DELETE FROM restore_fav');
  for (final row in await s.rows(
    'SELECT DISTINCT m.track_id, t.uid FROM ${lines(['track'])} AS x '
    '$songOfLine',
    [batch],
  )) {
    await s.run('INSERT INTO restore_fav VALUES (?, ?)', [
      row.read<int>('track_id'),
      lyricsPinUid(row.read<String>('uid')),
    ]);
  }
  final fits = [
    for (final text in const ['synced_text', 'plain_text'])
      'coalesce(length(CAST(x.$text AS BLOB)), 0) <= $_maxLyricsBytes',
  ].join(' AND ');
  s.invalid += await s.count(
    'SELECT count(*) AS n FROM '
    '${lines(['synced_text', 'plain_text'])} AS x WHERE NOT ($fits)',
    [batch],
  );
  await _keepLater(
    s,
    batch,
    'lyrics_pins',
    fields: [
      'provider_id',
      'provider_name',
      'remote_id',
      'synced_text',
      'plain_text',
      'instrumental',
      'romanized_text',
      'romanized_language',
      if (undoBreak != 1) 'ruby_json',
      'remote_duration_ms',
      'pinned_at',
    ],
    derived: {'uid': 'f.uid'},
    join: 'JOIN restore_fav AS f ON f.track_id = m.track_id',
    where: fits,
  );
}

/// Two lines of one cut link share a key: one is kept.
Future<void> importLyricsRejects(ImportSession s, String batch) async {
  final from = lines([
    'track',
    'provider_id',
    'remote_id',
    'content_hash',
    'rejected_at',
  ]);
  s.songSettings += await s.write(
    'INSERT INTO lyrics_rejects '
    '(track_id, provider_id, remote_id, content_hash, rejected_at) '
    'SELECT m.track_id, x.provider_id, x.remote_id, x.content_hash, '
    'x.rejected_at FROM $from AS x $songOfLine WHERE true ORDER BY x.n '
    '${undoBreak == 23 ? '' : 'ON CONFLICT (track_id, provider_id, remote_id) DO NOTHING'}',
    [batch],
  );
}

/// The live source of this device that a folder line `x` names.
const _folderSource =
    'JOIN restore_source AS o ON o.uid = x.source '
    'JOIN sources AS c ON c.id = o.source_id AND c.deleted_at IS NULL '
    "AND c.kind <> '${SourceKind.plugin}'";

/// A folder this device has a row for stays as it is: a removed row says the
/// user took the exclusion back.
Future<void> importExcludedFolders(ImportSession s, String batch) async {
  final from = lines(['source', 'folder_key', 'display_path']);
  for (final line in await s.rows(
    'SELECT x.folder_key, x.display_path, o.source_id FROM $from AS x '
    '$_folderSource WHERE ${undoBreak == 4 ? '1 OR ' : ''}'
    'NOT EXISTS (SELECT 1 FROM excluded_folders AS e '
    'WHERE e.source_id = o.source_id AND e.folder_key = x.folder_key) '
    'ORDER BY x.n',
    [batch],
  )) {
    await applyFolderExclusion(
      s.db,
      sourceId: line.read<int>('source_id'),
      folderKey: line.read<String>('folder_key'),
      displayPath: line.read<String>('display_path'),
      now: s.now,
    );
    s.excludedFolders++;
  }
}

/// An account with any folder row here, live or removed, keeps the choice of
/// this device. No scan is asked for: the app's own schedule finds the folders.
Future<void> importCloudFolders(ImportSession s, String batch) async {
  final from = lines(['source', 'folder_key', 'display_path']);
  const cloud = "AND c.kind <> '${SourceKind.local}'";
  // Answered once per account, before its first folder is written.
  await s.run(
    'INSERT OR IGNORE INTO restore_accounts '
    'SELECT o.source_id, ${undoBreak == 5 ? '1 OR ' : ''}'
    'NOT EXISTS (SELECT 1 FROM remote_library_folders '
    'AS f WHERE f.source_id = o.source_id) '
    'FROM $from AS x $_folderSource $cloud',
    [batch],
  );
  for (final line in await s.rows(
    'SELECT x.folder_key, x.display_path, o.source_id FROM $from AS x '
    '$_folderSource $cloud '
    'JOIN restore_accounts AS a ON a.source_id = o.source_id AND a.take = 1 '
    'ORDER BY x.n',
    [batch],
  )) {
    final added = await addRemoteLibraryFolder(
      s.db,
      line.read<int>('source_id'),
      line.read<String>('folder_key'),
      line.read<String>('display_path'),
      s.now,
    );
    if (added is FolderAdded) s.cloudFolders++;
    if (undoBreak == 6) {
      await s.run(
        'UPDATE source_mounts SET last_scan_at = NULL WHERE source_id = ?',
        [line.read<int>('source_id')],
      );
    }
  }
}

/// The parts of this file that name a folder of a source, not a song.
const folderParts = [BackupPart.excludedFolders, BackupPart.cloudFolders];
