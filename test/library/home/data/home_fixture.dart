import 'package:drift/drift.dart' show Value, Variable;
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/track_snapshot_batch.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/online/data/tracks/card_track_row.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';

import '../../../database/support/test_db.dart';

/// Local epoch ms of a date, so fixtures read the same in every zone.
int ms(int y, int m, int d, [int h = 12, int min = 0]) =>
    DateTime(y, m, d, h, min).millisecondsSinceEpoch;

/// A library song: [status] and [dupHidden] decide what a read sees; [album]
/// and [albumArtist] fill the album keys, [artists] the `track_artists` rows.
Future<int> addLibraryTrack(
  AppDatabase db,
  int sourceId,
  String name, {
  int addedAt = 1000,
  String status = TrackStatus.present,
  bool dupHidden = false,
  String? album,
  String? albumArtist,
  List<String> artists = const [],
  String? cover,
  int? year,
}) async {
  final key = albumKeyFor(
    album: album,
    albumArtist: albumArtist,
    artists: artists,
  );
  final id = await db
      .into(db.tracks)
      .insert(
        TracksCompanion.insert(
          uid: 'uid-$sourceId-$name',
          sourceId: sourceId,
          locator: '$name.flac',
          relPath: '$name.flac',
          title: name,
          status: Value(status),
          missingSince: Value(status == TrackStatus.missing ? addedAt : null),
          dupHidden: Value(dupHidden ? 1 : 0),
          album: Value(album),
          albumTitleKey: Value(key?.titleKey),
          albumArtistKey: Value(key?.artistKey),
          durationMs: const Value(180000),
          coverKey: Value(cover),
          year: Value(year),
          addedAt: addedAt,
          updatedAt: addedAt,
        ),
      );
  for (var i = 0; i < artists.length; i++) {
    await db
        .into(db.trackArtists)
        .insert(
          TrackArtistsCompanion.insert(
            trackId: id,
            artistKey: groupKey(artists[i]),
            artistName: artists[i],
            position: i,
          ),
        );
  }
  // The owners of the album, as the scanner writes them: the album artist,
  // else the first artist. Only for a song with an album key.
  final owner = albumArtist ?? (artists.isEmpty ? null : artists.first);
  if (key != null && owner != null) {
    await db
        .into(db.trackAlbumArtists)
        .insert(
          TrackAlbumArtistsCompanion.insert(
            trackId: id,
            artistKey: groupKey(owner),
            artistName: owner,
            position: 0,
          ),
        );
  }
  return id;
}

/// A plugin install as a source row; [removed] stamps `deleted_at`, as the
/// removal of the plugin does. The tracks it wrote stay.
Future<({int id, String uid})> addPluginSource(
  AppDatabase db,
  String root, {
  bool removed = false,
}) async {
  final uid = 'plugin-$root';
  final id = await addSource(
    db,
    kind: SourceKind.plugin,
    uid: uid,
    name: root,
    root: root,
  );
  if (removed) {
    await db.customStatement(
      'UPDATE sources SET deleted_at = 2000 WHERE id = ?',
      [id],
    );
  }
  return (id: id, uid: uid);
}

/// A `remote` row written the way the online writer does: a card turned into
/// a snapshot row by `cardTrackRow`, saved by `upsertTrackSnapshots`.
Future<int> addRemoteTrack(
  AppDatabase db,
  ({int id, String uid}) source,
  String locator, {
  int at = 1000,
  String? album,
  String? artist,
}) async {
  final row = cardTrackRow(
    OnlineCard(
      kind: OnlineCardKind.track,
      id: locator,
      title: locator,
      artist: artist,
      album: album == null ? null : CardRef(name: album),
    ),
    sourceId: source.id,
    sourceUid: source.uid,
    coverUrl: null,
    webUrl: const Value.absent(),
    now: at,
  );
  final ids = await upsertTrackSnapshots(db, db.tracks, [row]);
  return ids.single;
}

/// [n] bulk songs `<prefix>0..` of [sourceId] in one statement (scale tests;
/// the writer path is used by the small fixtures above). `added_at` of song
/// `i` is `addedBase + i * addedStep`. Returns the id of the first.
Future<int> bulkTracks(
  AppDatabase db,
  int sourceId,
  int n, {
  required String prefix,
  String status = TrackStatus.present,
  int addedBase = 1000,
  int addedStep = 1,
}) async {
  await db.customStatement(
    'WITH RECURSIVE n(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM n '
    'WHERE i < ${n - 1}) '
    'INSERT INTO tracks (uid, source_id, locator, rel_path, title, status, '
    'added_at, updated_at) '
    "SELECT '$prefix-' || i, $sourceId, '$prefix' || i, '$prefix' || i, "
    "'$prefix' || i, '$status', $addedBase + i * $addedStep, $addedBase + i * $addedStep FROM n",
  );
  final row = await db
      .customSelect(
        'SELECT min(id) AS first FROM tracks WHERE uid = ?',
        variables: [Variable.withString('$prefix-0')],
      )
      .getSingle();
  return row.read<int>('first');
}

/// One play of every song whose uid starts with `<prefix>-`, at
/// `playedBase + (id - firstId)`; the real triggers keep `play_stats`.
Future<void> bulkPlays(
  AppDatabase db,
  String prefix, {
  required int playedBase,
}) => db.customStatement(
  'INSERT INTO play_log (uid, track_id, played_at, device_id, skipped, '
  'updated_at) '
  "SELECT 'bp-' || id, id, $playedBase + id, 'device-1', 0, $playedBase + id "
  "FROM tracks WHERE uid LIKE '$prefix-%'",
);
