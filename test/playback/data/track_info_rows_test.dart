import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/data/track_info_rows.dart';

import '../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  Future<int> pluginSource(
    String root, {
    String? account,
    int? deletedAt,
  }) async {
    final id = await addSource(
      db,
      kind: SourceKind.plugin,
      root: root,
      name: 'Plugin $root',
    );
    await db.customStatement(
      'UPDATE sources SET account = ?, deleted_at = ? WHERE id = ?',
      [account, deletedAt, id],
    );
    return id;
  }

  Future<int> remoteTrack(
    int source,
    String locator, {
    String? codec,
    String? coverUrl,
    String? webUrl,
  }) async {
    final id = await addTrack(
      db,
      source,
      locator: locator,
      status: TrackStatus.remote,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(
        codec: Value(codec),
        coverUrl: Value(coverUrl),
        webUrl: Value(webUrl),
      ),
    );
    return id;
  }

  Future<TrackInfo> infoOf(int id) async =>
      (await loadTrackInfos(db, [TrackId(id)])).single;

  test('a plugin remote row carries its source and links', () async {
    final src = await pluginSource('install-1', account: 'acc-1');
    final id = await remoteTrack(
      src,
      'a1',
      coverUrl: 'https://cdn.example.com/c.jpg',
      webUrl: 'https://cdn.example.com/s/1',
    );
    expect(
      (await infoOf(id)).remote,
      RemoteTrackInfo(
        sourceId: src,
        installId: 'install-1',
        account: 'acc-1',
        locator: 'a1',
        coverUrl: 'https://cdn.example.com/c.jpg',
        webUrl: 'https://cdn.example.com/s/1',
      ),
    );
  });

  test('missing links stay null', () async {
    final src = await pluginSource('install-1');
    final remote = (await infoOf(await remoteTrack(src, 'a1'))).remote!;
    expect(remote.account, isNull);
    expect(remote.coverUrl, isNull);
    expect(remote.webUrl, isNull);
  });

  test('a local row has no remote and keeps the locator format', () async {
    final local = await addSource(db);
    final info = await infoOf(
      await addTrack(db, local, locator: 'x/song.flac'),
    );
    expect(info.remote, isNull);
    expect(info.format, 'FLAC');
  });

  test('a remote row never takes a format from its locator', () async {
    final src = await pluginSource('install-1');
    expect((await infoOf(await remoteTrack(src, 'abc.mp3'))).format, isNull);
    expect(
      (await infoOf(await remoteTrack(src, 'abc2.mp3', codec: 'OPUS'))).format,
      'OPUS',
    );
  });

  test('a soft-deleted plugin source still gives remote', () async {
    final src = await pluginSource('install-1', deletedAt: 5000);
    final info = await infoOf(await remoteTrack(src, 'a1'));
    expect(info.remote?.installId, 'install-1');
  });

  test('two sources with one root keep their own account', () async {
    final first = await pluginSource('install-1', account: 'acc-1');
    final second = await pluginSource('install-1', account: 'acc-2');
    final a = await remoteTrack(first, 'a1');
    final b = await remoteTrack(second, 'a1');
    final infos = await loadTrackInfos(db, [TrackId(a), TrackId(b)]);
    expect(infos.map((i) => i.remote?.account), ['acc-1', 'acc-2']);
  });

  test('a mixed chunk sets remote on the remote row only', () async {
    final local = await addSource(db);
    final src = await pluginSource('install-1');
    final l = await addTrack(db, local, locator: 'a.mp3');
    final r = await remoteTrack(src, 'a1');
    final infos = await loadTrackInfos(db, [TrackId(l), TrackId(r)]);
    expect(infos[0].remote, isNull);
    expect(infos[1].remote, isNotNull);
  });

  test('a source of another kind gives no remote', () async {
    final src = await addSource(db, kind: SourceKind.webdav, root: 'https://x');
    expect((await infoOf(await remoteTrack(src, 'a1'))).remote, isNull);
  });

  test('TrackInfo equality includes remote', () {
    TrackInfo make(RemoteTrackInfo? remote) => TrackInfo(
      id: const TrackId(1),
      title: 'Blinding Lights',
      status: TrackAvailability.remote,
      relPath: 'a1',
      remote: remote,
    );
    const r = RemoteTrackInfo(sourceId: 1, installId: 'i', locator: 'a1');
    expect(make(r), make(r));
    expect(make(r), isNot(make(null)));
    expect(
      make(r),
      isNot(
        make(const RemoteTrackInfo(sourceId: 1, installId: 'j', locator: 'a1')),
      ),
    );
  });
}
