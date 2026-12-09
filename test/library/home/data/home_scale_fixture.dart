import 'package:kanaru/src/database/database.dart';

import '../../../database/support/test_db.dart';
import 'home_fixture.dart';

/// A library at scale for the cost test and the local benchmark.
///
/// * [library] visible songs with album and artist keys (about 10 songs per
///   album, 1500 artists), added five minutes apart from a year back;
/// * [remote] `remote` rows on two plugin installs, one of them removed;
/// * [played] songs with [perTrack] plays each, [remoteShare] of them online,
///   spread over two years so a slice falls in the memories window;
/// * [artists] library artists and [localPlaysRecent] (second shape: almost
///   every played song is online, 15 library artists whose songs were played
///   lately).
Future<void> seedScale(
  AppDatabase db, {
  required int library,
  required int remote,
  required int played,
  required int perTrack,
  double remoteShare = 0.25,
  int artists = 1500,
  bool localPlaysRecent = false,
  int? unevenArtists,
  bool libraryAddedLately = false,
  required DateTime now,
}) async {
  final src = await addSource(db);
  final a = await addPluginSource(db, 'install-a');
  final b = await addPluginSource(db, 'install-b', removed: true);
  final yearAgo = now
      .subtract(const Duration(days: 365))
      .millisecondsSinceEpoch;
  // `libraryAddedLately`: a small library added in the last days (the shelf
  // Mới thêm has rows); else five minutes apart over the year.
  await bulkTracks(
    db,
    src,
    library,
    prefix: 'l',
    addedBase: libraryAddedLately
        ? now.subtract(const Duration(days: 3)).millisecondsSinceEpoch
        : yearAgo,
    addedStep: libraryAddedLately ? 60000 : 300000,
  );
  await db.customStatement(
    "UPDATE tracks SET album_artist_key = 'aa' || (id % 500), "
    "album_title_key = 'al' || (id % ${library ~/ 10 + 1}), album = 'x' "
    "WHERE uid LIKE 'l-%'",
  );
  if (unevenArtists == null) {
    await db.customStatement(
      'INSERT INTO track_artists (track_id, artist_key, artist_name, '
      "position) SELECT id, 'ar' || (id % $artists), 'Artist', 0 FROM tracks "
      "WHERE uid LIKE 'l-%'",
    );
  } else {
    // A few artists own thousands of songs, most own a handful: the artist
    // number is a cubed pseudo-random fraction of [unevenArtists]. Albums,
    // covers and owner rows are filled too, so the album count and photo
    // reads have real work.
    final u = '(((id * 7919) % 1000) / 1000.0)';
    await db.customStatement(
      'INSERT INTO track_artists (track_id, artist_key, artist_name, '
      "position) SELECT id, 'ar' || CAST($u * $u * $u * $unevenArtists AS "
      "INTEGER), 'Artist', 0 FROM tracks WHERE uid LIKE 'l-%'",
    );
    await db.customStatement(
      'UPDATE tracks SET album_artist_key = (SELECT artist_key FROM '
      "track_artists WHERE track_id = tracks.id), album_title_key = 'al' || "
      "(id / 12), cover_key = 'c' || (id % 4000), year = 1990 + (id % 30) "
      "WHERE uid LIKE 'l-%'",
    );
    await db.customStatement(
      'INSERT INTO track_album_artists (track_id, artist_key, artist_name, '
      'position) SELECT track_id, artist_key, artist_name, 0 FROM '
      'track_artists',
    );
  }
  await bulkTracks(
    db,
    a.id,
    remote ~/ 2,
    prefix: 'ra',
    status: TrackStatus.remote,
  );
  await bulkTracks(
    db,
    b.id,
    remote - remote ~/ 2,
    prefix: 'rb',
    status: TrackStatus.remote,
  );

  final remotePlayed = (played * remoteShare).round();
  final localPlayed = played - remotePlayed;
  await _plays(db, 'l', localPlayed, perTrack, now, recent: localPlaysRecent);
  await _plays(db, 'ra', remotePlayed, perTrack, now);
}

/// Plays of the first [songs] songs of `<prefix>-`, [perTrack] each, at
/// pseudo-random moments of the two years before [now].
Future<void> _plays(
  AppDatabase db,
  String prefix,
  int songs,
  int perTrack,
  DateTime now, {
  bool recent = false,
}) async {
  if (songs <= 0) return;
  // `recent`: the songs were played in the last 30 days (a listener whose
  // library songs are few but new, so they sit inside the recency window).
  final span = Duration(days: recent ? 30 : 730).inMilliseconds;
  final base = now.millisecondsSinceEpoch - span;
  await db.customStatement(
    'WITH RECURSIVE k(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM k '
    'WHERE i < ${perTrack - 1}) '
    'INSERT INTO play_log (uid, track_id, played_at, device_id, skipped, '
    'updated_at) '
    "SELECT 'sp-' || t.id || '-' || k.i, t.id, "
    '$base + ((t.id * 104729000 + k.i * 790123457 + t.id * k.i * 99991) % $span), '
    "'device-1', 0, 1 FROM (SELECT id FROM tracks WHERE uid LIKE '$prefix-%' "
    'ORDER BY id LIMIT $songs) t, k',
  );
}

/// Runs [body] three times and returns the median time in microseconds.
Future<int> median3(Future<void> Function() body) async {
  final times = <int>[];
  for (var i = 0; i < 3; i++) {
    final sw = Stopwatch()..start();
    await body();
    times.add(sw.elapsedMicroseconds);
  }
  times.sort();
  return times[1];
}

/// Rows of `play_log` and `tracks`, for a sanity line in a test's reason.
Future<String> countsOf(AppDatabase db) async {
  final r = await db
      .customSelect(
        'SELECT (SELECT count(*) FROM tracks) AS t, '
        '(SELECT count(*) FROM play_log) AS p, '
        '(SELECT count(*) FROM play_stats) AS s',
      )
      .getSingle();
  return 'tracks ${r.read<int>('t')}, plays ${r.read<int>('p')}, '
      'stats ${r.read<int>('s')}';
}
