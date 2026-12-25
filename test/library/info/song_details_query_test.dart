import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/info/song_details_query.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import '../../support/test_cloud_connections.dart';

void main() {
  late AppDatabase db;
  late int source;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    source = await addSource(db, name: 'Nhạc');
    await addMount(db, source, root: '/home/u/Music/');
  });

  Future<SongDetails?> read(int id) =>
      watchSongDetails(db, TrackId(id), traitsOf: testTraitsOf).first;

  Future<void> artists(int id, List<String> names) async {
    for (var i = 0; i < names.length; i++) {
      await db
          .into(db.trackArtists)
          .insert(
            TrackArtistsCompanion.insert(
              trackId: id,
              artistKey: 'k-${names[i]}',
              artistName: names[i],
              position: i,
            ),
          );
    }
  }

  Future<void> owners(int id, List<String> keys) async {
    for (var i = 0; i < keys.length; i++) {
      await db
          .into(db.trackAlbumArtists)
          .insert(
            TrackAlbumArtistsCompanion.insert(
              trackId: id,
              artistKey: keys[i],
              artistName: keys[i],
              position: i,
            ),
          );
    }
  }

  Future<void> genres(int id, List<String> names) async {
    for (var i = 0; i < names.length; i++) {
      await db
          .into(db.trackGenres)
          .insert(
            TrackGenresCompanion.insert(
              trackId: id,
              genreKey: names[i].toLowerCase(),
              genreName: names[i],
              position: i,
            ),
          );
    }
  }

  test('a present track gives every field', () async {
    final id = await addTrack(
      db,
      source,
      locator: 'Rock/Band/a.flac',
      title: 'Song',
      rating: 4,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(
        album: Value('Album'),
        albumArtist: Value('Band'),
        albumArtistKey: Value('band'),
        albumTitleKey: Value('album'),
        albumDisplayArtist: Value('The Band'),
        genre: Value('Rock'),
        composer: Value('Me'),
        language: Value('vi'),
        languageDetected: Value(1),
        year: Value(2019),
        trackNo: Value(3),
        trackTotal: Value(10),
        discNo: Value(1),
        discTotal: Value(2),
        durationMs: Value(215000),
        codec: Value('FLAC'),
        bitrate: Value(900),
        sampleRate: Value(44100),
        bitDepth: Value(16),
        channels: Value(2),
        sizeBytes: Value(123),
        mtimeMs: Value(777),
        coverKey: Value('cover'),
        scanError: Value('bad frame'),
      ),
    );
    await genres(id, ['Rock']);
    await owners(id, ['band']);
    await db
        .into(db.trackDetails)
        .insert(
          TrackDetailsCompanion.insert(
            trackId: Value(id),
            comment: const Value('note'),
            lrcLocator: const Value('Rock/Band/a.lrc'),
            extraTags: Value(
              encodeExtraTags(
                releaseDate: '2019-07-15',
                description: 'desc',
                rgTrackGain: -7.21,
                rgTrackKind: ReplayGainKind.rg,
                rgTrackPeak: 0.988542,
                rgAlbumGain: -9.38,
                rgAlbumKind: ReplayGainKind.r128,
                rgAlbumPeak: 0.991234,
              ),
            ),
          ),
        );
    final d = (await read(id))!;
    expect(d.title, 'Song');
    expect(d.id, TrackId(id));
    expect(d.albumArtist, 'Band');
    expect(d.genre, 'Rock');
    expect(d.coverSeed, AlbumKey('band', 'album').encode());
    expect(d.status, SongFileStatus.present);
    expect(d.missingSince, isNull);
    expect(d.album, 'Album');
    expect(d.albumKey, AlbumKey('band', 'album'));
    expect(d.albumArtistKey, ArtistKey('band'));
    expect(d.albumArtistDisplay, 'The Band');
    expect(d.genreKey, 'rock');
    expect(d.composer, 'Me');
    expect((d.language, d.languageDetected), ('vi', true));
    expect((d.year, d.releaseDate?.month, d.releaseDate?.day), (2019, 7, 15));
    expect((d.trackNo, d.trackTotal, d.discNo, d.discTotal), (3, 10, 1, 2));
    expect(d.comment, 'note');
    expect(d.description, 'desc');
    expect(d.lrcLocator, 'Rock/Band/a.lrc');
    expect((d.durationMs, d.codec, d.format), (215000, 'FLAC', 'FLAC'));
    expect(
      (d.bitrate, d.sampleRate, d.bitDepth, d.channels),
      (900, 44100, 16, 2),
    );
    expect(
      (
        d.rgTrackGain,
        d.rgTrackKind,
        d.rgTrackPeak,
        d.rgAlbumGain,
        d.rgAlbumKind,
        d.rgAlbumPeak,
      ),
      (
        -7.21,
        ReplayGainKind.rg,
        0.988542,
        -9.38,
        ReplayGainKind.r128,
        0.991234,
      ),
    );
    expect(d.path, '/home/u/Music/Rock/Band/a.flac');
    expect(d.sourceRoot, '/home/u/Music');
    expect(d.sourceName, 'Nhạc');
    expect((d.folder!.folderKey, d.folder!.name), ('Rock/Band', 'Band'));
    expect((d.sizeBytes, d.mtimeMs, d.addedAt), (123, 777, 1000));
    expect(d.scanError, 'bad frame');
    expect(d.rating, 4);
    expect(d.coverKey, 'cover');
  });

  test('a track in the music folder root names the source as folder', () async {
    final id = await addTrack(db, source, locator: 'a.mp3');
    final d = (await read(id))!;
    expect((d.folder!.folderKey, d.folder!.name), ('', 'Nhạc'));
  });

  test('a missing track is read with its missingSince', () async {
    final id = await addTrack(
      db,
      source,
      locator: 'a.mp3',
      status: TrackStatus.missing,
      now: 555,
    );
    final d = (await read(id))!;
    expect(d.status, SongFileStatus.missing);
    expect(d.missingSince, 555);
    expect(d.path, '/home/u/Music/a.mp3');
  });

  test('hidden and unknown tracks give null', () async {
    final hidden = await addTrack(
      db,
      source,
      locator: 'h.mp3',
      status: TrackStatus.hidden,
    );
    expect(await read(hidden), isNull);
    expect(await read(9999), isNull);
  });

  test('a remote track loads, with no file fields', () async {
    final plugin = await addSource(db, kind: SourceKind.plugin, root: 'inst');
    final remote = await addTrack(
      db,
      plugin,
      locator: 'a.b/c.mp3',
      title: 'Online',
      status: TrackStatus.remote,
    );
    final d = (await read(remote))!;
    expect(d.title, 'Online');
    expect(d.status, SongFileStatus.remote);
    expect(d.path, isNull);
    expect(d.sourceRoot, isNull);
    // The locator is the plugin's id, never a file name.
    expect(d.format, isNull);
    expect(d.missingSince, isNull);
  });

  test(
    'an online song without artist rows keeps the stored artist text',
    () async {
      final plugin = await addSource(db, kind: SourceKind.plugin, root: 'inst');
      final id = await addTrack(
        db,
        plugin,
        locator: 'a.b/c.mp3',
        status: TrackStatus.remote,
      );
      await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
        const TracksCompanion(artist: Value('The Weeknd; Daft Punk')),
      );
      final d = (await read(id))!;
      expect(d.artists, isEmpty);
      expect(d.artistText, 'The Weeknd; Daft Punk');
    },
  );

  test('an online song knows its plugin, account and stored links', () async {
    final plugin = await addSource(db, kind: SourceKind.plugin, root: 'inst');
    await db.customStatement('UPDATE sources SET account = ? WHERE id = ?', [
      'install:5',
      plugin,
    ]);
    final id = await addTrack(
      db,
      plugin,
      locator: 'song-9',
      status: TrackStatus.remote,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(
        webUrl: Value('https://music.audius.co/x'),
        coverUrl: Value('https://cdn.audius.co/c.jpg'),
      ),
    );
    final remote = (await read(id))!.remote!;
    expect(remote.sourceId, plugin);
    expect(remote.installId, 'inst');
    expect(remote.account, 'install:5');
    expect(remote.locator, 'song-9');
    expect(remote.webUrl, 'https://music.audius.co/x');
    expect(remote.coverUrl, 'https://cdn.audius.co/c.jpg');
  });

  test(
    'a repository install has no account; a local song has no origin',
    () async {
      final plugin = await addSource(db, kind: SourceKind.plugin, root: 'inst');
      final online = await addTrack(
        db,
        plugin,
        locator: 'song-9',
        status: TrackStatus.remote,
      );
      final remote = (await read(online))!.remote!;
      expect(remote.account, isNull);
      expect(remote.webUrl, isNull);
      final local = await addTrack(db, source, locator: 'a.mp3');
      expect((await read(local))!.remote, isNull);
    },
  );

  test('artist rows win, a song without any artist has no text', () async {
    final tagged = await addTrack(db, source, locator: 'a.mp3');
    await artists(tagged, ['Amy']);
    await (db.update(db.tracks)..where((t) => t.id.equals(tagged))).write(
      const TracksCompanion(artist: Value('Amy')),
    );
    expect((await read(tagged))!.artistText, isNull);
    final bare = await addTrack(db, source, locator: 'b.mp3');
    expect((await read(bare))!.artistText, isNull);
  });

  test('no play_stats row gives zero counts and null dates', () async {
    final d = (await read(await addTrack(db, source, locator: 'a.mp3')))!;
    expect((d.playCount, d.skipCount), (0, 0));
    expect((d.firstPlayedAt, d.lastPlayedAt), (null, null));
    expect(d.comment, isNull);
    expect(d.releaseDate, isNull);
  });

  test('artists keep their position and the album artist stays', () async {
    final id = await addTrack(db, source, locator: 'a.mp3');
    await artists(id, ['Zed', 'Amy', 'Max']);
    await owners(id, ['k-Zed', 'k-Amy']);
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(
        albumArtist: Value('Zed'),
        albumArtistKey: Value('k-Zed'),
      ),
    );
    final d = (await read(id))!;
    expect([for (final a in d.artists) a.name], ['Zed', 'Amy', 'Max']);
    expect(d.artists.first.key, ArtistKey('k-Zed'));
    expect(d.albumArtist, 'Zed');
    // One link, to the first owner.
    expect(d.albumArtistKey, ArtistKey('k-Zed'));
  });

  test('genre text stays whole, the link key is the first genre', () async {
    final id = await addTrack(db, source, locator: 'a.mp3');
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(genre: Value('Rock; Pop')),
    );
    await genres(id, ['Rock', 'Pop']);
    final d = (await read(id))!;
    expect((d.genre, d.genreKey), ('Rock; Pop', 'rock'));
  });

  test('a change only in track_genres re-emits the details', () async {
    final id = await addTrack(db, source, locator: 'a.mp3');
    await genres(id, ['Rock']);
    final seen = <String?>[];
    final sub = watchSongDetails(db, TrackId(id), traitsOf: testTraitsOf)
        .listen((d) {
          seen.add(d?.genreKey);
        });
    addTearDown(sub.cancel);
    await pumpEventQueue();
    await db.customStatement('DELETE FROM track_genres');
    await genres(id, ['Jazz']);
    await pumpEventQueue(times: 50);
    expect(seen.first, 'rock');
    expect(seen.last, 'jazz');
  });

  test('a cue suffix is stripped from the path and the format', () async {
    final id = await addTrack(db, source, locator: 'cd/album.flac#3');
    final d = (await read(id))!;
    expect(d.path, '/home/u/Music/cd/album.flac');
    expect(d.format, 'FLAC');
  });

  Future<SongDetails> cloud(String kind, {int tagsVersion = 1}) async {
    final server = await addSource(db, kind: kind, name: 'Cloud');
    await addMount(db, server, root: 'https://dav.example/');
    final id = await addTrack(
      db,
      server,
      locator: 'x/a.mp3',
      status: TrackStatus.present,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(tagsVersion: Value(tagsVersion)),
    );
    return (await read(id))!;
  }

  test('a Subsonic song gives its id and no path', () async {
    final d = await cloud(SourceKind.subsonic, tagsVersion: 0);
    expect(
      (d.cloudKind, d.cloudSongId, d.path, d.folder, d.cloudTagsPending),
      (SourceKind.subsonic, 'x/a.mp3', null, null, false),
    );
  });

  test('a WebDAV song not read yet gives its stored path', () async {
    final d = await cloud(SourceKind.webdav, tagsVersion: 0);
    expect(
      (d.cloudKind, d.cloudSongId, d.path, d.cloudTagsPending),
      (SourceKind.webdav, null, 'x/a.mp3', true),
    );
    expect(d.folder, isNotNull);
  });

  test('a song of a source this build does not have has no path', () async {
    final d = await cloud('x-gone', tagsVersion: 0);
    expect((d.title, d.sourceName), ('Title', 'Cloud'));
    expect(
      (d.cloudKind, d.cloudSongId, d.path, d.folder, d.cloudTagsPending),
      (null, null, null, null, false),
    );
  });

  test('a plugin song keeps its folder', () async {
    final d = await cloud(SourceKind.plugin);
    expect(d.folder, isNotNull);
    expect(d.cloudKind, isNull);
  });

  test('a source without a mount has no path', () async {
    final other = await addSource(db, name: 'Cloud');
    final id = await addTrack(db, other, locator: 'x/a.mp3');
    final d = (await read(id))!;
    expect((d.path, d.sourceRoot), (null, null));
    expect(d.sourceName, 'Cloud');
  });
}
