import 'package:drift/drift.dart';

import '../../database/app_database.dart';
import '../../database/tables.dart' show SourceKind, TrackStatus;
import '../../foundation/path/posix_path.dart';
import '../../media/domain/track_id.dart';
import '../domain/lyrics_facts.dart';
import '../domain/online/source_item.dart';
import 'lyrics_choice_store.dart';

/// The lyrics facts of one track, re-emitted when the track row, its details
/// or its choice change; `null` for an unknown track. Equal values are not
/// emitted twice. Playability and the audio path are not here: they come only
/// from the playback resolver.
Stream<LyricsFacts?> watchLyricsFacts(AppDatabase db, TrackId id) {
  return db
      .customSelect(
        'SELECT t.revision AS revision, d.lrc_locator AS lrc_locator, '
        'd.lrc_revision AS lrc_revision, c.mode AS mode, '
        't.title AS title, t.artist AS artist, t.album AS album, '
        't.duration_ms AS duration_ms, t.status AS status, '
        't.locator AS locator, s.uid AS source_uid, s.kind AS source_kind, '
        's.root AS source_root, s.account AS source_account, '
        's.deleted_at AS source_deleted_at, '
        '(SELECT group_concat(artist_name, char(31)) FROM '
        '(SELECT artist_name FROM track_artists WHERE track_id = t.id '
        'ORDER BY position)) AS artists '
        'FROM tracks t '
        'LEFT JOIN sources s ON s.id = t.source_id '
        'LEFT JOIN track_details d ON d.track_id = t.id '
        'LEFT JOIN track_lyrics_choices c ON c.track_id = t.id '
        'WHERE t.id = ?',
        variables: [Variable.withInt(id.value)],
        readsFrom: {
          db.tracks,
          db.sources,
          db.trackDetails,
          db.trackLyricsChoices,
          db.trackArtists,
        },
      )
      .watchSingleOrNull()
      .map(
        (row) => row == null
            ? null
            : LyricsFacts(
                trackId: id,
                trackRevision: row.readNullable<String>('revision'),
                lrcLocator: row.readNullable<String>('lrc_locator'),
                lrcRevision: row.readNullable<String>('lrc_revision'),
                off: row.readNullable<String>('mode') == lyricsModeOff,
                file: row.readNullable<String>('mode') == lyricsModeFile,
                title: row.readNullable<String>('title'),
                artist: row.readNullable<String>('artist'),
                artists: [
                  ...?row.readNullable<String>('artists')?.split('\u001f'),
                ],
                album: row.readNullable<String>('album'),
                duration: switch (row.readNullable<int>('duration_ms')) {
                  final ms? when ms > 0 => Duration(milliseconds: ms),
                  _ => null,
                },
                item: _itemOf(row),
                cloudItem: _cloudItemOf(row),
              ),
      )
      .distinct();
}

/// The streaming-plugin item of the row, decided like `remoteRefOf`: a live
/// plugin source and a remote track.
SourceItem? _itemOf(QueryRow row) {
  final root = row.readNullable<String>('source_root');
  if (row.readNullable<int>('source_deleted_at') != null ||
      row.readNullable<String>('status') != TrackStatus.remote ||
      row.readNullable<String>('source_kind') != SourceKind.plugin ||
      root == null) {
    return null;
  }
  return SourceItem(
    installId: root,
    account: row.readNullable<String>('source_account'),
    itemId: row.read<String>('locator'),
  );
}

/// The cloud lyrics target of a live Subsonic or WebDAV row (`present` or
/// `remote`). Scanned WebDAV (`present`) rows only yield an item when
/// `track_details.lrc_locator` is already known so no speculative requests are
/// sent; unscanned browsed WebDAV (`remote`) rows fall back to the sibling
/// `<stem>.lrc` path when `lrc_locator` has not been recorded yet.
CloudLyricsItem? _cloudItemOf(QueryRow row) {
  if (row.readNullable<int>('source_deleted_at') != null) return null;
  final status = row.readNullable<String>('status');
  if (status != TrackStatus.present && status != TrackStatus.remote) {
    return null;
  }
  final uid = row.readNullable<String>('source_uid');
  if (uid == null || uid.isEmpty) return null;
  final kind = row.readNullable<String>('source_kind');
  if (kind == SourceKind.subsonic) {
    final locator = row.readNullable<String>('locator');
    if (locator == null || locator.isEmpty) return null;
    return CloudLyricsItem(
      sourceUid: uid,
      kind: kind!,
      locator: locator,
      revision: row.readNullable<String>('revision'),
    );
  }
  if (kind == SourceKind.webdav) {
    final lrc = row.readNullable<String>('lrc_locator');
    if (lrc != null && lrc.isNotEmpty) {
      return CloudLyricsItem(
        sourceUid: uid,
        kind: kind!,
        locator: lrc,
        revision: row.readNullable<String>('lrc_revision'),
      );
    }
    if (status == TrackStatus.remote) {
      final locator = row.readNullable<String>('locator');
      final derived = locator == null || locator.isEmpty
          ? null
          : _derivedWebDavLrcLocator(locator);
      if (derived != null) {
        return CloudLyricsItem(
          sourceUid: uid,
          kind: kind!,
          locator: derived,
          revision: row.readNullable<String>('revision'),
        );
      }
    }
    return null;
  }
  return null;
}

String? _derivedWebDavLrcLocator(String locator) {
  final stem = fileStemOf(locator);
  if (stem.isEmpty) return null;
  final folder = folderKeyOf(locator);
  return folder.isEmpty ? '$stem.lrc' : '$folder/$stem.lrc';
}
