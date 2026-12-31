import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';

import '../../database/support/test_db.dart';
import '../support/fake_remote_playback.dart';

void main() {
  late AppDatabase db;
  late LocalPlayableResolver resolver;
  late int src;

  setUp(() async {
    db = openTestDb();
    resolver = LocalPlayableResolver(db);
    src = await addSource(db, root: '/music');
    await addMount(db, src, root: '/music');
  });
  tearDown(() => db.close());

  Future<Playable> one(int id) async =>
      (await resolver.resolve([TrackId(id)]))[TrackId(id)]!;

  test('a present local track joins the mount root and the locator', () async {
    final id = await addTrack(db, src, locator: 'Rock/Live/a.flac');
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(durationMs: Value(1234)),
    );
    expect(await one(id), const LocalFile('/music/Rock/Live/a.flac', 1234));
  });

  test('a locator is kept byte for byte (NFD)', () async {
    const nfd = 'Béla/cáncion.mp3';
    final id = await addTrack(db, src, locator: nfd);
    final p = await one(id) as LocalFile;
    expect(p.path, '/music/$nfd');
    expect(p.path.codeUnits, '/music/$nfd'.codeUnits);
  });

  test('status decides the reason', () async {
    final missing = await addTrack(
      db,
      src,
      locator: 'm.mp3',
      status: TrackStatus.missing,
    );
    final hidden = await addTrack(
      db,
      src,
      locator: 'h.mp3',
      status: TrackStatus.hidden,
    );
    final remote = await addTrack(
      db,
      src,
      locator: 'r.mp3',
      status: TrackStatus.remote,
    );
    expect(await one(missing), const Unplayable(UnplayableReason.missing));
    expect(await one(hidden), const Unplayable(UnplayableReason.hidden));
    expect(await one(remote), const Unplayable(UnplayableReason.remote));
  });

  test('a remote source kind is remote', () async {
    final web = await addSource(db, kind: SourceKind.webdav, name: 'dav');
    final id = await addTrack(db, web, locator: 'x.mp3');
    expect(await one(id), const Unplayable(UnplayableReason.remote));
  });

  for (final loc in ['disc.flac#1', 'disc.flac#01', 'disc.flac#123']) {
    test('CUE locator $loc', () async {
      final id = await addTrack(db, src, locator: loc);
      expect(await one(id), const Unplayable(UnplayableReason.cue));
    });
  }

  test('a hash inside the name is not a CUE track', () async {
    final id = await addTrack(db, src, locator: 'C# Minor.flac');
    expect(await one(id), isA<LocalFile>());
  });

  test('a removed source', () async {
    final id = await addTrack(db, src, locator: 'a.mp3');
    await db.customStatement('UPDATE sources SET deleted_at = 5 WHERE id = ?', [
      src,
    ]);
    expect(await one(id), const Unplayable(UnplayableReason.removedSource));
  });

  test('a disabled mount and a missing mount', () async {
    final id = await addTrack(db, src, locator: 'a.mp3');
    await db.customStatement(
      'UPDATE source_mounts SET enabled = 0 WHERE source_id = ?',
      [src],
    );
    expect(await one(id), const Unplayable(UnplayableReason.noMount));
    final other = await addSource(db, name: 'other');
    final id2 = await addTrack(db, other, locator: 'b.mp3');
    expect(await one(id2), const Unplayable(UnplayableReason.noMount));
  });

  test('an unknown id', () async {
    expect(await one(424242), const Unplayable(UnplayableReason.unknownTrack));
  });

  test('more than 500 ids in one call', () async {
    final first = await addTrack(db, src, locator: 't0.mp3');
    for (var i = 1; i < 600; i++) {
      await addTrack(db, src, locator: 't$i.mp3');
    }
    final ids = [for (var i = 0; i < 600; i++) TrackId(first + i)];
    final out = await resolver.resolve([...ids, ids.first]);
    expect(out, hasLength(600));
    expect(out.values.every((p) => p is LocalFile), isTrue);
  });

  test('decidePlayable is pure', () {
    expect(
      decidePlayable(null),
      const Unplayable(UnplayableReason.unknownTrack),
    );
  });

  group('cloud sources of any kind', () {
    const kind = 'third-cloud';
    late _CaptureCloudPort port;
    late int cloud;
    late String uid;
    CloudSourceBlock? block;
    final asked = <String>[];

    setUp(() async {
      port = _CaptureCloudPort();
      block = null;
      asked.clear();
      resolver = LocalPlayableResolver(
        db,
        remote: port,
        blockOf: (k) {
          asked.add(k);
          return block;
        },
      );
      cloud = await addSource(db, kind: kind, root: '');
      uid = (await (db.select(
        db.sources,
      )..where((s) => s.id.equals(cloud))).getSingle()).uid;
    });

    Future<List<TrackId>> songs({bool gone = false}) async {
      final ids = [
        await addTrack(db, cloud, locator: 'a.flac'),
        await addTrack(db, cloud, locator: 'b', status: TrackStatus.remote),
        if (gone)
          await addTrack(db, cloud, locator: 'c', status: TrackStatus.remote),
      ];
      if (gone) {
        await (db.update(db.tracks)..where((t) => t.id.equals(ids.last))).write(
          const TracksCompanion(scanError: Value('cloud_gone')),
        );
      }
      return [for (final id in ids) TrackId(id)];
    }

    test('a usable one reaches the port with its kind', () async {
      final got = await resolver.resolve(await songs());
      expect(got.values, everyElement(isA<RemoteStream>()));
      expect(port.calls, 2);
      for (final ref in port.refs) {
        expect(ref.origin, CloudOrigin(uid));
        expect(ref.sourceKind, kind);
      }
    });

    for (final (why, reason) in [
      (CloudSourceBlock.locked, UnplayableReason.sourceLocked),
      (CloudSourceBlock.notRegistered, UnplayableReason.sourceNotRegistered),
    ]) {
      test('a blocked one (${why.name}) never reaches the port', () async {
        final ids = await songs(gone: true);
        block = why;
        final got = await resolver.resolve(ids);
        expect(got.values, everyElement(Unplayable(reason)));
        // The words of a stop on it name the account.
        expect(
          got.values.map((v) => (v as Unplayable).sourceName),
          everyElement(isNotNull),
        );
        expect(port.calls, 0);

        await (db.update(db.sources)..where((s) => s.id.equals(cloud))).write(
          const SourcesCompanion(deletedAt: Value(1)),
        );
        final removed = await resolver.resolve(ids);
        expect(
          removed.values,
          everyElement(const Unplayable(UnplayableReason.remote)),
        );
      });
    }

    test('a file and a plugin song are never asked about', () async {
      final plugin = await addSource(db, kind: SourceKind.plugin, root: 'i');
      await resolver.resolve([
        TrackId(await addTrack(db, src, locator: 'f.mp3')),
        TrackId(
          await addTrack(db, plugin, locator: 'p', status: TrackStatus.remote),
        ),
      ]);
      expect(asked, isEmpty);
    });
  });

  group('remote rows', () {
    late int plugin;
    late FakeRemotePlayback port;
    late LocalPlayableResolver remote;

    setUp(() async {
      port = FakeRemotePlayback();
      remote = LocalPlayableResolver(db, remote: port);
      plugin = await addSource(db, kind: SourceKind.plugin, root: 'inst-1');
      await (db.update(db.sources)..where((s) => s.id.equals(plugin))).write(
        const SourcesCompanion(account: Value('g2')),
      );
    });

    Future<int> remoteTrack(String locator, {int? durationMs}) async {
      final id = await addTrack(
        db,
        plugin,
        locator: locator,
        status: TrackStatus.remote,
      );
      await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
        TracksCompanion(durationMs: Value(durationMs)),
      );
      return id;
    }

    Future<Playable> askRemote(int id) async =>
        (await remote.resolve([TrackId(id)]))[TrackId(id)]!;

    test('the default port keeps remote tracks unplayable', () async {
      final id = await remoteTrack('a');
      expect(await one(id), const Unplayable(UnplayableReason.remote));
    });

    test('a plugin row asks the port with its ref', () async {
      final id = await remoteTrack('a b', durationMs: 5000);
      final got = await askRemote(id);
      expect(got, isA<RemoteStream>());
      expect((got as RemoteStream).installId, 'inst-1');
      expect(got.durationMs, 5000);
      expect(
        port.refs.single,
        RemoteTrackRef(
          sourceId: plugin,
          installId: 'inst-1',
          account: 'g2',
          locator: 'a b',
          durationMs: 5000,
        ),
      );
    });

    test('removed and locked answers pass through', () async {
      final id = await remoteTrack('a');
      port.removed.add('inst-1');
      expect(
        await askRemote(id),
        const Unplayable(UnplayableReason.sourceRemoved),
      );
      port.removed.clear();
      port.locked.add('inst-1');
      expect(await askRemote(id), const Unplayable(UnplayableReason.proLocked));
    });

    test(
      'a deleted source is removedSource and the port is not called',
      () async {
        final id = await remoteTrack('a');
        await (db.update(db.sources)..where((s) => s.id.equals(plugin))).write(
          const SourcesCompanion(deletedAt: Value(5)),
        );
        expect(
          await askRemote(id),
          const Unplayable(UnplayableReason.removedSource),
        );
        expect(port.urlForCalls, 0);
      },
    );

    test('cloud rows pass trackId, cloud_gone stays missing, tombstones return remote and revive works', () async {
      final dav = await addSource(
        db,
        kind: SourceKind.webdav,
        root: 'https://x',
      );
      final sub = await addSource(
        db,
        kind: SourceKind.subsonic,
        root: 'https://y',
      );
      final davPresent = await addTrack(
        db,
        dav,
        locator: 'present.flac',
        status: TrackStatus.present,
      );
      final davRemote = await addTrack(
        db,
        dav,
        locator: 'a.flac',
        status: TrackStatus.remote,
      );
      final subRemote = await addTrack(
        db,
        sub,
        locator: 'song-1',
        status: TrackStatus.remote,
      );
      final cloudPort = _CaptureCloudPort();
      final cloudResolver = LocalPlayableResolver(db, remote: cloudPort);
      final got = await cloudResolver.resolve([
        TrackId(davPresent),
        TrackId(davRemote),
        TrackId(subRemote),
      ]);
      expect(got[TrackId(davPresent)], isA<RemoteStream>());
      expect(got[TrackId(davRemote)], isA<RemoteStream>());
      expect(got[TrackId(subRemote)], isA<RemoteStream>());
      expect(cloudPort.calls, 3);
      expect(cloudPort.refs.map((r) => r.trackId).toSet(), {
        davPresent,
        davRemote,
        subRemote,
      });

      await (db.update(db.tracks)..where((t) => t.id.equals(davRemote))).write(
        const TracksCompanion(scanError: Value('cloud_gone')),
      );
      final davUid = (await (db.select(
        db.sources,
      )..where((s) => s.id.equals(dav))).getSingle()).uid;
      expect(
        (await cloudResolver.resolve([TrackId(davRemote)]))[TrackId(davRemote)],
        Unplayable(
          UnplayableReason.missing,
          origin: CloudOrigin(davUid, kind: SourceKind.webdav),
        ),
      );
      expect(cloudPort.calls, 3);

      // Tombstoned cloud sources return Unplayable(remote) without calling port.
      await (db.update(db.sources)..where((s) => s.id.equals(dav))).write(
        const SourcesCompanion(deletedAt: Value(123)),
      );
      await (db.update(db.sources)..where((s) => s.id.equals(sub))).write(
        const SourcesCompanion(deletedAt: Value(123)),
      );
      final dead = await cloudResolver.resolve([
        TrackId(davPresent),
        TrackId(davRemote),
        TrackId(subRemote),
      ]);
      expect(
        dead[TrackId(davPresent)],
        const Unplayable(UnplayableReason.remote),
      );
      expect(
        dead[TrackId(davRemote)],
        const Unplayable(UnplayableReason.remote),
      );
      expect(
        dead[TrackId(subRemote)],
        const Unplayable(UnplayableReason.remote),
      );
      expect(cloudPort.calls, 3);

      // Reviving the source restores playback for live rows.
      await (db.update(db.sources)..where((s) => s.id.equals(sub))).write(
        const SourcesCompanion(deletedAt: Value(null)),
      );
      expect(
        (await cloudResolver.resolve([TrackId(subRemote)]))[TrackId(subRemote)],
        isA<RemoteStream>(),
      );
      expect(cloudPort.calls, 4);
    });

    test(
      'one throwing and one hanging urlFor leave only those entries',
      () async {
        final ok = await remoteTrack('ok');
        final boom = await remoteTrack('boom');
        final hang = await remoteTrack('hang');
        port.throwing.add('boom');
        port.hanging.add('hang');
        // Real time: the resolver waits 2 s for the hanging call.
        final sw = Stopwatch()..start();
        final out = await remote.resolve([
          TrackId(ok),
          TrackId(boom),
          TrackId(hang),
        ]);
        sw.stop();
        expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
        expect(port.urlForCalls, 3);
        expect(out[TrackId(ok)], isA<RemoteStream>());
        expect(out[TrackId(boom)], const Unplayable(UnplayableReason.remote));
        expect(out[TrackId(hang)], const Unplayable(UnplayableReason.remote));
      },
    );

    test('120 remote ids are each asked once', () async {
      final ids = [for (var i = 0; i < 120; i++) await remoteTrack('t$i')];
      final out = await remote.resolve([for (final i in ids) TrackId(i)]);
      expect(out.values.whereType<RemoteStream>(), hasLength(120));
      expect(port.urlForCalls, 120);
    });

    test(
      'the resolver keeps its port when the port provider is invalidated',
      () {
        var builds = 0;
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            remotePlaybackProvider.overrideWith((ref) {
              builds++;
              return port;
            }),
          ],
        );
        addTearDown(container.dispose);
        final first = container.read(playableResolverProvider);
        container.invalidate(remotePlaybackProvider);
        expect(container.read(playableResolverProvider), same(first));
        expect(builds, 1);
      },
    );

    test('a port answer outside its contract is unplayable', () async {
      final id = await remoteTrack('a');
      final bad = [
        const LocalFile('/etc/passwd', null),
        RemoteStream(
          Uri.parse('http://127.0.0.1:1/t'),
          null,
          installId: 'other',
          sourceName: 'Zing',
        ),
        const Unplayable(UnplayableReason.missing),
        for (final url in [
          'file:///etc/passwd',
          'http://example.com:80/x',
          'https://example.com/x',
          'https://127.0.0.1:1/x',
          'http://localhost:1/x',
          'http://[::1]:1/x',
          'http://127.0.0.1/x',
          'http://u:p@127.0.0.1:1/x',
          'http://127.0.0.1:1',
        ])
          RemoteStream(
            Uri.parse(url),
            null,
            installId: 'inst-1',
            sourceName: 'Zing',
          ),
      ];
      for (final answer in bad) {
        final r = LocalPlayableResolver(db, remote: _Fixed(answer));
        expect(
          (await r.resolve([TrackId(id)]))[TrackId(id)],
          const Unplayable(UnplayableReason.remote),
        );
      }
    });

    test('a plugin row without an install id never reaches the port', () async {
      final bare = await addSource(db, kind: SourceKind.plugin);
      final id = await addTrack(
        db,
        bare,
        locator: 'a',
        status: TrackStatus.remote,
      );
      expect(await askRemote(id), const Unplayable(UnplayableReason.remote));
      expect(port.urlForCalls, 0);
    });

    test('a hidden plugin row never reaches the port', () async {
      final id = await addTrack(
        db,
        plugin,
        locator: 'a',
        status: TrackStatus.hidden,
      );
      expect(await askRemote(id), const Unplayable(UnplayableReason.hidden));
      expect(port.urlForCalls, 0);
    });

    test('a local row beside a plugin source still joins its mount', () async {
      await addMount(db, plugin, root: '/elsewhere');
      final id = await addTrack(db, src, locator: 'x/a.flac');
      expect(await askRemote(id), const LocalFile('/music/x/a.flac', null));
      expect(port.urlForCalls, 0);
    });
  });
}

class _Fixed implements RemotePlayback {
  _Fixed(this.answer);
  final Playable answer;
  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async => answer;
  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) async => null;
  @override
  Future<RemoteFailure?> failureOf(Uri uri) async => null;
  @override
  RemoteFailure? startLost(Uri uri) => null;

  @override
  void prepare(Uri uri) {}

  @override
  bool dropCached(Uri uri) => false;
}

class _CaptureCloudPort extends NoRemotePlayback {
  var calls = 0;
  final refs = <RemoteTrackRef>[];

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async {
    calls++;
    refs.add(ref);
    return RemoteStream(
      Uri.parse('http://127.0.0.1:1/tok/source-cloud/uid/${ref.trackId ?? 1}'),
      ref.durationMs,
      origin: ref.origin,
      sourceName: 'Cloud',
    );
  }
}
