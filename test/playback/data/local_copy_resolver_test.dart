import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/data/chosen_version_resolver.dart';
import 'package:hilody/src/playback/data/local_copy_resolver.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:path/path.dart' as p;

import '../../database/support/test_db.dart';
import '../../support/test_app_paths.dart';
import '../support/controller_harness.dart' show ManualTicker;
import '../support/fake_local_copies.dart';

/// Answers what a test scripts, so every inner answer can be tried.
/// The head of a FLAC file.
final _flac = [...'fLaC'.codeUnits, 0, 0, 0, 34];

class _Inner implements PlayableResolver {
  Playable answer = const Unplayable(UnplayableReason.remote);

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async => {
    for (final id in ids) id: answer,
  };
}

class _Selects extends QueryInterceptor {
  int count = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    count++;
    return super.runSelect(executor, statement, args);
  }
}

RemoteStream _stream(RemoteOrigin origin) => RemoteStream(
  Uri.parse('http://127.0.0.1:1/a'),
  1000,
  origin: origin,
  sourceName: 'Cloud',
);

const _cloud = CloudOrigin('u1', kind: SourceKind.subsonic);

void main() {
  late AppDatabase db;
  late Directory data;
  late Directory offline;
  late FakeLocalCopies copies;
  late _Inner inner;
  late LocalCopyResolver resolver;
  late int cloud;
  late int id;

  File put(String name) => File(p.join(offline.path, name))
    ..createSync(recursive: true)
    ..writeAsBytesSync(_flac);

  LocalCopyFile keep(int track, [String? name, String format = 'flac']) {
    final file = LocalCopyFile(fileName: name ?? '$track.flac', format: format);
    copies.ready = {...copies.ready, track: file};
    return file;
  }

  Future<Playable> one([int? track]) async =>
      (await resolver.resolve([TrackId(track ?? id)]))[TrackId(track ?? id)]!;

  setUp(() async {
    db = openTestDb();
    data = Directory.systemTemp.createTempSync('copies');
    offline = Directory(p.join(data.path, localCopiesDirName))..createSync();
    copies = FakeLocalCopies();
    inner = _Inner();
    resolver = LocalCopyResolver(inner, db, copies: copies, dataDir: data.path);
    cloud = await addSource(db, kind: SourceKind.subsonic, name: 'sub');
    id = await addTrack(db, cloud, locator: 'x', status: TrackStatus.remote);
    await db.customStatement(
      'UPDATE tracks SET duration_ms = 4321 WHERE id = $id',
    );
    put('$id.flac');
  });

  tearDown(() async {
    await db.close();
    data.deleteSync(recursive: true);
  });

  test('a valid copy answers for a cloud track', () async {
    final file = keep(id);
    final got = await one() as LocalCopy;
    expect(got.path, p.join(offline.path, '$id.flac'));
    expect(got.durationMs, 4321);
    expect(got.format, 'flac');
    expect(got.trackId, id);
    expect(got.file, same(file));
  });

  test('without a copy the inner answer stays', () async {
    expect(await one(), same(inner.answer));
  });

  test('a batch costs one query, and none without a copy in it', () async {
    final ids = [TrackId(id)];
    for (var i = 0; i < 3; i++) {
      final track = await addTrack(
        db,
        cloud,
        locator: 'b$i',
        status: TrackStatus.remote,
      );
      put('$track.flac');
      ids.add(TrackId(track));
    }
    final counter = _Selects();
    Future<Map<TrackId, Playable>> counted() => db.runWithInterceptor(
      () => resolver.resolve(ids),
      interceptor: counter,
    );
    await counted();
    expect(counter.count, 0);
    for (final track in ids) {
      keep(track.value);
    }
    expect((await counted()).values, everyElement(isA<LocalCopy>()));
    expect(counter.count, 1);
  });

  test('only three kinds of inner answer are replaced', () async {
    keep(id);
    final replaced = <Playable>[
      _stream(_cloud),
      _stream(const PluginOrigin('inst')),
      const Unplayable(UnplayableReason.remote),
      const Unplayable(UnplayableReason.missing, origin: _cloud),
    ];
    for (final answer in replaced) {
      inner.answer = answer;
      expect(await one(), isA<LocalCopy>(), reason: '$answer');
    }
    final kept = <Playable>[
      const LocalFile('/music/a.flac', 1),
      const Unplayable(UnplayableReason.missing),
      const Unplayable(UnplayableReason.missing, origin: PluginOrigin('inst')),
      for (final reason in UnplayableReason.values)
        if (reason != UnplayableReason.remote &&
            reason != UnplayableReason.missing)
          Unplayable(reason, origin: _cloud),
    ];
    for (final answer in kept) {
      inner.answer = answer;
      expect(await one(), same(answer), reason: '$answer');
    }
  });

  test('a cloud track the server no longer has plays its copy', () async {
    resolver = LocalCopyResolver(
      LocalPlayableResolver(db),
      db,
      copies: copies,
      dataDir: data.path,
    );
    await db.customStatement(
      "UPDATE tracks SET scan_error = 'cloud_gone' WHERE id = $id",
    );
    keep(id);
    expect(await one(), isA<LocalCopy>());
  });

  test(
    'the song of a plugin plays its copy, a locked one only after a lapse',
    () async {
      final plugin = await addSource(db, kind: SourceKind.plugin, root: 'inst');
      final song = await addTrack(
        db,
        plugin,
        locator: 'p',
        status: TrackStatus.remote,
      );
      put('$song.flac');
      keep(song);
      var lapsed = false;
      var locked = <String>{};
      resolver = LocalCopyResolver(
        inner,
        db,
        copies: copies,
        dataDir: data.path,
        lapsed: (kind) => kind == SourceKind.plugin && lapsed,
        lockedPlugins: () async => locked,
      );
      inner.answer = _stream(const PluginOrigin('inst'));
      expect(await one(song), isA<LocalCopy>());
      for (final answer in <Playable>[
        _stream(const PluginOrigin('inst')),
        const Unplayable(UnplayableReason.proLocked),
      ]) {
        inner.answer = answer;
        locked = {'inst'};
        lapsed = false;
        expect(await one(song), same(answer), reason: '$answer');
        lapsed = true;
        expect(await one(song), isA<LocalCopy>(), reason: '$answer');
      }
      inner.answer = const Unplayable(UnplayableReason.sourceRemoved);
      expect(await one(song), same(inner.answer));
      resolver = LocalCopyResolver(
        inner,
        db,
        copies: copies,
        dataDir: data.path,
        lockedPlugins: () async => throw StateError('unknown'),
      );
      inner.answer = _stream(const PluginOrigin('inst'));
      expect(await one(song), same(inner.answer));
    },
  );

  test('a keeper offering a removed account, a hidden or lost track, or a '
      'local one is not believed', () async {
    final gone = await addSource(db, kind: SourceKind.webdav, name: 'old');
    final removed = await addTrack(db, gone, locator: 'r');
    await db.customStatement(
      'UPDATE sources SET deleted_at = 5 WHERE id = $gone',
    );
    final hidden = await addTrack(
      db,
      cloud,
      locator: 'h',
      status: TrackStatus.hidden,
    );
    final lost = await addTrack(
      db,
      cloud,
      locator: 'm',
      status: TrackStatus.missing,
    );
    final local = await addSource(db, root: '/music', name: 'local');
    final own = await addTrack(db, local, locator: 'o.mp3');
    for (final track in [removed, hidden, lost, own]) {
      put('$track.flac');
      keep(track);
      expect(await one(track), same(inner.answer), reason: 'track $track');
    }
  });

  test('a file name that is not exactly the track id and one extension is '
      'refused', () async {
    put('${id + 1}.flac');
    put('$id.partial');
    put('$id.flac.partial');
    put('sub/$id.flac');
    File(p.join(data.path, '$id.flac')).writeAsBytesSync([1]);
    for (final name in [
      'sub/$id.flac',
      '../$id.flac',
      '$id..flac',
      p.join(offline.path, '$id.flac'),
      '${id + 1}.flac',
      '$id.partial',
      '$id.flac.partial',
      '$id',
      '$id.',
      '$id.gone',
    ]) {
      keep(id, name);
      expect(await one(), same(inner.answer), reason: name);
    }
  });

  test('a folder or a link is refused', () async {
    final outside = File(p.join(data.path, 'outside'))..writeAsBytesSync([1]);
    Link(p.join(offline.path, '$id.ogg')).createSync(outside.path);
    Directory(p.join(offline.path, '$id.wav')).createSync();
    for (final ext in ['ogg', 'wav']) {
      keep(id, '$id.$ext', ext);
      expect(await one(), same(inner.answer), reason: ext);
    }
  });

  test('a format outside the cloud list is refused', () async {
    keep(id, null, 'matroska');
    expect(await one(), same(inner.answer));
  });

  test('a file whose disk does not answer in time keeps the inner answer, and '
      'the others of the batch still answer', () async {
    final other = await addTrack(
      db,
      cloud,
      locator: 'o',
      status: TrackStatus.remote,
    );
    put('$other.flac');
    keep(id);
    keep(other);
    final stuck = Completer<FileSystemEntityType>();
    addTearDown(() => stuck.complete(FileSystemEntityType.notFound));
    final checked = Completer<void>();
    final limit = ManualTicker();
    resolver = LocalCopyResolver(
      inner,
      db,
      copies: copies,
      dataDir: data.path,
      typeOf: (path) {
        if (!path.endsWith('/$id.flac')) {
          return SynchronousFuture(FileSystemEntityType.file);
        }
        return stuck.future;
      },
      sniff: (_, _) {
        checked.complete();
        return SynchronousFuture('flac');
      },
      timer: limit.call,
    );
    final got = resolver.resolve([TrackId(id), TrackId(other)]);
    // No disk work is left for the other file, only microtasks.
    await checked.future;
    await pumpEventQueue();
    expect(limit.made.single.length, const Duration(seconds: 2));
    limit.fire();

    final answers = await got;
    expect(answers[TrackId(id)], same(inner.answer));
    expect(answers[TrackId(other)], isA<LocalCopy>());
    expect(copies.broken, isEmpty);
    expect(limit.active, 0);
  });

  test(
    'two askers at once count one refusal, and the new copy is used',
    () async {
      put('$id.flac').writeAsStringSync('<html>Sign in</html>');
      keep(id);
      await Future.wait([one(), one()]);
      expect(await one(), same(inner.answer));

      put('$id.flac');
      keep(id);
      expect(await one(), isA<LocalCopy>());
    },
  );

  test('a copy that opens clears the older suspicion', () async {
    put('$id.flac');
    keep(id);
    final old = await one() as LocalCopy;
    await resolver.refuse(old, 7);
    keep(id);
    resolver.copyOpened(await one() as LocalCopy);
    resolver.streamOpened(7);
    expect(copies.broken, isEmpty);
  });

  test('a long tag is not scanned for playlist markers', () async {
    final tag = '#EXTM3U'.codeUnits;
    put('$id.mp3').writeAsBytesSync([
      ...'ID3'.codeUnits, 4, 0, 0, 0, 0, 0, tag.length, //
      ...tag, 0xFF, 0xFB, 0x90, 0,
    ]);
    keep(id, '$id.mp3', 'mp3');
    expect(await one(), isA<LocalCopy>());
  });

  test('a file that does not hold its recorded format is refused and '
      'reported', () async {
    final wrong = {
      'HTML': '<html>Sign in</html>'.codeUnits,
      'mp3': [0xFF, 0xFB, 0x90, 0x00, 0, 0, 0, 0],
      'empty': <int>[],
    };
    for (final MapEntry(key: what, value: bytes) in wrong.entries) {
      resolver = LocalCopyResolver(
        inner,
        db,
        copies: copies,
        dataDir: data.path,
      );
      copies.broken.clear();
      put('$id.flac').writeAsBytesSync(bytes);
      keep(id);
      expect(await one(), same(inner.answer), reason: what);
      expect(copies.broken, [id], reason: what);
      expect(await one(), same(inner.answer), reason: what);
      expect(copies.broken, [id], reason: '$what: told once');
    }
  });

  test('an ID3 tag longer than the first read is read through', () async {
    // 100 kB of tag, then the frame.
    put('$id.mp3').writeAsBytesSync([
      ...'ID3'.codeUnits, 4, 0, 0, 0, 6, 13, 32, //
      ...List.filled(100000, 0),
      0xFF, 0xFB, 0x90, 0x00,
    ]);
    keep(id, '$id.mp3', 'mp3');
    expect(await one(), isA<LocalCopy>());
  });

  test('a file that passed is not read again until its size or time '
      'changes', () async {
    final file = put('$id.flac');
    final time = DateTime(2026);
    file.setLastModifiedSync(time);
    keep(id);
    expect(await one(), isA<LocalCopy>());

    file.writeAsBytesSync(List.filled(_flac.length, 0x41));
    file.setLastModifiedSync(time);
    expect(await one(), isA<LocalCopy>());

    file.setLastModifiedSync(DateTime(2027));
    expect(await one(), same(inner.answer));
  });

  test('the copies folder itself may be a link', () async {
    final disk = Directory(p.join(data.path, 'disk'))..createSync();
    offline.deleteSync(recursive: true);
    Link(offline.path).createSync(disk.path);
    File(p.join(disk.path, '$id.flac')).writeAsBytesSync(_flac);
    keep(id);
    expect(await one(), isA<LocalCopy>());
  });

  test('a refused copy is not offered again until the keeper has a new one, '
      'and one still on disk is not reported', () async {
    keep(id);
    final refused = resolver.refuse(await one() as LocalCopy, 7);
    expect(await one(), same(inner.answer), reason: 'refused at the call');
    await refused;
    expect(copies.broken, isEmpty);
    keep(id);
    expect(await one(), isA<LocalCopy>());
  });

  test(
    'a refused copy whose file is gone is reported at once, and once',
    () async {
      keep(id);
      final copy = await one() as LocalCopy;
      File(copy.path).deleteSync();
      await resolver.refuse(copy, 7);
      expect(copies.broken, [id]);
      resolver.streamOpened(7);
      expect(copies.broken, [id]);
    },
  );

  test('a refused copy is reported when the stream of its own entry opens, '
      'also after the keeper made a new object for it', () async {
    keep(id);
    await resolver.refuse(await one() as LocalCopy, 7);
    resolver.streamOpened(8);
    expect(copies.broken, isEmpty);
    keep(id);
    resolver.streamOpened(7);
    resolver.streamOpened(7);
    expect(copies.broken, [id]);
  });

  test(
    'a new file or format of the keeper is not reported for the old one',
    () async {
      for (final (name, format) in [('$id.mp3', 'mp3'), ('$id.flac', 'ogg')]) {
        resolver = LocalCopyResolver(
          inner,
          db,
          copies: copies,
          dataDir: data.path,
        );
        keep(id);
        final copy = await one() as LocalCopy;
        keep(id, name, format);
        await resolver.refuse(copy, 7);
        resolver.streamOpened(7);
        expect(copies.broken, isEmpty, reason: '$name $format');
      }
    },
  );

  test('a track refused twice streams until the app restarts', () async {
    for (var i = 0; i < 2; i++) {
      keep(id);
      await resolver.refuse(await one() as LocalCopy, 7);
    }
    keep(id);
    expect(await one(), same(inner.answer));
  });

  test('the app wraps its resolver only when a keeper exists', () {
    ProviderContainer make(LocalCopies? keeper) {
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appPathsProvider.overrideWithValue(TestAppPaths.single(data)),
          localCopiesProvider.overrideWithValue(keeper),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    expect(
      make(null).read(playableResolverProvider),
      isA<ChosenVersionResolver>().having(
        (r) => r.inner,
        'inner',
        isA<LocalPlayableResolver>(),
      ),
    );
    expect(
      make(copies).read(playableResolverProvider),
      isA<ChosenVersionResolver>().having(
        (r) => r.inner,
        'inner',
        isA<LocalCopyResolver>(),
      ),
    );
  });
}
