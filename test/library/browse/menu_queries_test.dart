import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/menu_queries.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import 'support/library_fixture.dart';

void main() {
  late AppDatabase db;
  late int src;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    src = await addSource(db, name: 'My Music');
  });

  Future<int> add(
    String locator, {
    List<String> artists = const [],
    String? album,
    String? albumArtist,
    int? durationMs,
    String status = TrackStatus.present,
  }) => addLibraryTrack(
    db,
    source: src,
    locator: locator,
    artists: artists,
    album: album,
    albumArtist: albumArtist,
    durationMs: durationMs,
    status: status,
  );

  group('track links', () {
    test('album, artists in tag order, folder', () async {
      await add(
        'Lossless/Hi-Res/1.flac',
        artists: ['Zed', 'Abe'],
        album: 'Al',
        albumArtist: 'Zed',
      );
      final id = await add(
        'Lossless/Hi-Res/2.flac',
        artists: ['Zed', 'Abe'],
        album: 'Al',
        albumArtist: 'Zed',
      );
      final l = (await trackLinks(db, TrackId(id)))!;
      expect(l.albumKey, AlbumKey('zed', 'al'));
      expect(l.albumTitle, 'Al');
      expect(l.artists.map((a) => a.name), ['Zed', 'Abe']);
      expect(l.artists.first.key, ArtistKey('zed'));
      expect(l.albumArtists, isEmpty);
      expect(l.folder.folderKey, 'Lossless/Hi-Res');
      expect(l.folder.name, 'Hi-Res');
      expect(l.folder.songCount, 2);
      expect(l.folder.sourceId, src);
    });

    test('album artist shows only when no track artist is it', () async {
      final various = await add(
        '1.flac',
        artists: ['A', 'B'],
        album: 'Mix',
        albumArtist: 'Various',
      );
      final inside = await add(
        '2.flac',
        artists: ['A', 'B'],
        album: 'Mix',
        albumArtist: 'a',
      );
      expect(
        (await trackLinks(db, TrackId(various)))!.albumArtists.single.name,
        'Various',
      );
      expect((await trackLinks(db, TrackId(inside)))!.albumArtists, isEmpty);
    });

    test('album artist link is the first owner, hidden when that owner is a '
        'track artist', () async {
      final other = await add(
        '1.flac',
        artists: ['Cat'],
        album: 'Duet',
        albumArtist: 'Ann; Bob',
      );
      final first = await add(
        '2.flac',
        artists: ['Ann'],
        album: 'Duet',
        albumArtist: 'Ann; Bob',
      );
      final link = (await trackLinks(db, TrackId(other)))!.albumArtists;
      expect(link.single.key, ArtistKey('ann'));
      expect(link.single.name, 'Ann; Bob');
      expect((await trackLinks(db, TrackId(first)))!.albumArtists, isEmpty);
    });

    test('no album, root folder takes the source name', () async {
      final id = await add('loose.flac', artists: ['A']);
      final l = (await trackLinks(db, TrackId(id)))!;
      expect(l.albumKey, isNull);
      expect(l.albumTitle, isNull);
      expect(l.folder.folderKey, '');
      expect(l.folder.name, 'My Music');
    });

    test('gone or hidden track gives null', () async {
      final hidden = await add('h.flac', status: TrackStatus.hidden);
      expect(await trackLinks(db, TrackId(hidden)), isNull);
      expect(await trackLinks(db, const TrackId(999)), isNull);
      final missing = await add('m.flac', status: TrackStatus.missing);
      expect(await trackLinks(db, TrackId(missing)), isNull);
    });

    test(
      'a remote row has links, with no album, artist or file path',
      () async {
        final id = await add('yt-abc', status: TrackStatus.remote);
        final l = await trackLinks(db, TrackId(id));
        expect(l, isNotNull);
        expect(l!.artists, isEmpty);
        expect(l.filePath, isNull);
        expect(l.pluginGone, isFalse);
      },
    );

    group('plugin rows', () {
      Future<int> remoteOf({
        required String installId,
        required String origin,
        required int installedAt,
        String? account,
        int? removedAt,
      }) async {
        await db
            .into(db.plugins)
            .insert(
              PluginsCompanion.insert(
                installId: installId,
                kind: 'streaming',
                name: 'Audius',
                version: 1,
                apiVersion: 1,
                manifestJson: '{}',
                packageSha256: 'a' * 64,
                origin: origin,
                repoUrl: Value(
                  origin == 'repo' ? 'https://x.test/p.json' : null,
                ),
                repoSlug: Value(origin == 'repo' ? 'audius' : null),
                originLabel: Value(origin == 'file' ? 'a.zip' : null),
                consentedHostsJson: '[]',
                installedAt: installedAt,
                updatedAt: installedAt,
                removedAt: Value(removedAt),
              ),
            );
        final source = await addSource(
          db,
          kind: SourceKind.plugin,
          name: 'Audius',
          root: installId,
        );
        if (account != null) {
          await (db.update(db.sources)..where((s) => s.id.equals(source)))
              .write(SourcesCompanion(account: Value(account)));
        }
        return addLibraryTrack(
          db,
          source: source,
          locator: 'a1',
          status: TrackStatus.remote,
        );
      }

      test('a live repository install is not gone', () async {
        final id = await remoteOf(
          installId: 'audius',
          origin: 'repo',
          installedAt: 5,
        );
        final l = (await trackLinks(db, TrackId(id)))!;
        expect(l.pluginGone, isFalse);
        expect(l.sourceName, 'Audius');
      });

      test('a removed install is gone and keeps the source name', () async {
        final id = await remoteOf(
          installId: 'audius',
          origin: 'repo',
          installedAt: 5,
          removedAt: 9,
        );
        final l = (await trackLinks(db, TrackId(id)))!;
        expect(l.pluginGone, isTrue);
        expect(l.sourceName, 'Audius');
      });

      test('a file install is gone once it was installed again', () async {
        final id = await remoteOf(
          installId: 'audius',
          origin: 'file',
          installedAt: 20,
          account: 'install:5',
        );
        expect((await trackLinks(db, TrackId(id)))!.pluginGone, isTrue);
      });

      test('a file install is live for its own account', () async {
        final id = await remoteOf(
          installId: 'audius',
          origin: 'file',
          installedAt: 5,
          account: 'install:5',
        );
        expect((await trackLinks(db, TrackId(id)))!.pluginGone, isFalse);
      });
    });
  });

  test('folders of a scope: counts per folder, most files first', () async {
    await add('CD1/1.flac', artists: ['A'], album: 'Al', albumArtist: 'A');
    await add('CD1/2.flac', artists: ['A'], album: 'Al', albumArtist: 'A');
    await add('CD2/3.flac', artists: ['A'], album: 'Al', albumArtist: 'A');
    await add('3.flac', artists: ['A'], album: 'Al', albumArtist: 'A');
    await add('CD1/other.flac', artists: ['B'], album: 'Else');
    final f = await foldersOf(db, SongScope.album(AlbumKey('a', 'al')));
    expect(f.map((r) => (r.folderKey, r.name, r.songCount)), [
      ('CD1', 'CD1', 2),
      ('', 'My Music', 1),
      ('CD2', 'CD2', 1),
    ]);
  });

  group('track file path', () {
    test('absolute path from the mount root', () async {
      await addMount(db, src, root: '/home/me/Music/');
      final id = await add('Rock/a.flac');
      expect(
        (await trackLinks(db, TrackId(id)))!.filePath,
        '/home/me/Music/Rock/a.flac',
      );
    });

    test('a CUE suffix is dropped', () async {
      await addMount(db, src, root: '/m');
      final id = await add('Rock/b.flac#2');
      expect((await trackLinks(db, TrackId(id)))!.filePath, '/m/Rock/b.flac');
    });

    test('no mount: no path', () async {
      final id = await add('a.flac');
      expect((await trackLinks(db, TrackId(id)))!.filePath, isNull);
    });
  });

  group('selection duration', () {
    test('sums visible tracks and reports the others', () async {
      final a = await add('a.flac', durationMs: 100);
      final b = await add('b.flac', durationMs: 20);
      final none = await add('c.flac');
      final hidden = await add(
        'h.flac',
        durationMs: 5,
        status: TrackStatus.hidden,
      );
      final remote = await add(
        'yt-1',
        durationMs: 3,
        status: TrackStatus.remote,
      );
      final r = await selectionDuration(db, [
        for (final i in [a, b, none, hidden, 999, remote]) TrackId(i),
      ]);
      expect(r.durationMs, 123);
      expect(r.absent, [TrackId(hidden), const TrackId(999)]);
    });

    test('20k ids are read in chunks without loading rows', () async {
      final a = await add('a.flac', durationMs: 7);
      final ids = [TrackId(a), for (var i = 1000; i < 21000; i++) TrackId(i)];
      final r = await selectionDuration(db, ids);
      expect(r.durationMs, 7);
      expect(r.absent, hasLength(20000));
    });
  });
}
