import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';

import 'store_harness.dart';

void main() {
  late Directory dir;
  var queue = const <String>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('upkeep');
    queue = const [];
  });
  tearDown(() => dir.delete(recursive: true));

  StreamKey key(String name, [String uid = 'source']) =>
      StreamKey(StreamRoute.cloud, uid, name);

  Future<StreamStore> open({
    int cap = 1 << 30,
    Future<int?> Function(Directory)? freeSpace,
    Pauses? pauses,
  }) async {
    final store = StreamStore(
      dir,
      capBytes: cap,
      queueOrder: () => queue,
      freeSpace: freeSpace ?? (_) async => null,
      pause: pauses?.call,
    );
    addTearDown(store.close);
    if (pauses != null) addTearDown(pauses.releaseAll);
    await store.ready;
    return store;
  }

  /// A committed 100 byte song whose track uid is its name.
  Future<StreamCopy> put(
    StreamStore store,
    String name, [
    String uid = 'source',
  ]) async {
    final copy = (await store.create(key(name, uid), info(100, name)))!;
    store.write(copy, 0, bytes(100));
    await store.closeCopy(copy);
    await store.settle();
    return copy;
  }

  Set<String> kept(StreamStore store, List<String> names) => {
    for (final n in names)
      if (store.lookup(key(n)) != null) n,
  };

  test('eviction waits for a queue order that has to be read', () async {
    final store = StreamStore(
      dir,
      queueOrder: () async => ['b'],
      freeSpace: (_) async => null,
    );
    addTearDown(store.close);
    await store.ready;
    await put(store, 'a');
    await put(store, 'b');

    // Least recently used first would drop `b`; it is queued, so `a` goes.
    await (await store.openReader(store.lookup(key('b'))!))!.close();
    await (await store.openReader(store.lookup(key('a'))!))!.close();
    await store.setCap(150);
    expect(kept(store, ['a', 'b']), {'b'});
  });

  test('eviction: unqueued by last use, then the queue order', () async {
    final store = await open();
    const names = ['a', 'b', 'c', 'd'];
    for (final n in names) {
      await put(store, n);
    }
    // `a` becomes the most recently used.
    await (await store.openReader(store.lookup(key('a'))!))!.close();
    queue = ['d', 'c'];

    await store.setCap(350);
    expect(kept(store, names), {'a', 'c', 'd'});
    await store.setCap(250);
    expect(kept(store, names), {'c', 'd'});
    await store.setCap(150);
    expect(kept(store, names), {'c'});
    expect(store.totalBytes, 100);
  });

  test('a later run evicts by the file times', () async {
    var store = StreamStore(dir);
    await store.ready;
    for (final n in ['a', 'b']) {
      await put(store, n);
    }
    await store.close();
    final old = DateTime.now().subtract(const Duration(days: 2));
    for (final name in await files(dir)) {
      final file = File('${dir.path}/$name');
      if (!name.endsWith('.json')) continue;
      if (!(await file.readAsString()).contains('"b"')) continue;
      final data = (await files(dir)).firstWhere(
        (f) => f.endsWith('.data') && f.startsWith(name.split('.').first),
      );
      await File('${dir.path}/$data').setLastModified(old);
    }

    store = await open();
    await store.setCap(150);
    expect(kept(store, ['a', 'b']), {'a'});
  });

  test('opening a song marks its data file used', () async {
    final store = await open();
    await put(store, 'a');
    final data = File(
      '${dir.path}/'
      '${(await files(dir)).firstWhere((f) => f.endsWith('.data'))}',
    );
    final old = DateTime.now().subtract(const Duration(days: 2));
    await data.setLastModified(old);

    await (await store.openReader(store.lookup(key('a'))!))!.close();
    expect(
      (await data.lastModified()).difference(old),
      greaterThan(const Duration(days: 1)),
    );
  });

  test('eviction goes down to 90 % of the cap', () async {
    final store = await open();
    for (final n in ['a', 'b', 'c', 'd']) {
      await put(store, n);
    }
    // 80 bytes over, so one song would reach the cap itself but not 90 %.
    await store.setCap(320);
    expect(store.totalBytes, 200);
  });

  test('a queue that cannot be read counts as empty', () async {
    var store = StreamStore(dir);
    await store.ready;
    await put(store, 'a');
    await put(store, 'b');
    await store.close();
    store = StreamStore(dir, queueOrder: () => throw StateError('disposed'));
    addTearDown(store.close);
    await store.ready;

    await store.setCap(150);
    expect(store.totalBytes, 100);
  });

  test('a held song stays, and goes once released', () async {
    final store = await open(cap: 150);
    store.hold(key('a'));
    store.hold(key('a'));
    await put(store, 'a');
    await put(store, 'b');
    expect(kept(store, ['a', 'b']), {'a'});

    store.hold(key('b'));
    await put(store, 'b');
    expect(kept(store, ['a', 'b']), {'a', 'b'});
    store.release(key('b'));
    await store.settle();
    expect(kept(store, ['a', 'b']), {'a'});

    await store.setCap(10);
    store.release(key('a'));
    await store.settle();
    expect(kept(store, ['a']), {'a'});
    store.release(key('a'));
    await store.settle();
    expect(kept(store, ['a']), isEmpty);
    expect(await files(dir), isEmpty);
  });

  test('a short disk drops songs, then stops writing', () async {
    var free = 1 << 40;
    final store = await open(freeSpace: (_) async => free);
    for (final n in ['a', 'b']) {
      await put(store, n);
    }
    // 50 bytes under the reserve: one song makes up for it.
    free = StreamStore.reservedFreeBytes - 50;
    await store.close();
    final next = await open(freeSpace: (_) async => free);
    await next.settle();
    expect(kept(next, ['a', 'b']), hasLength(1));
    expect(await next.create(key('c'), info()), isNotNull);

    free = 0;
    await next.close();
    final full = await open(freeSpace: (_) async => free);
    await full.settle();
    expect(await full.create(key('d'), info()), isNull);
    free = 1 << 40;
    expect(await full.create(key('d'), info()), isNotNull);
  });

  test('no copy is made once close began during a space check', () async {
    Completer<int?>? answer;
    final asked = Completer<void>();
    final store = await open(
      freeSpace: (_) {
        if (answer == null) return Future.value(0);
        asked.complete();
        return answer.future;
      },
    );
    await store.settle();
    answer = Completer();
    final created = store.create(key('a'), info());
    await asked.future;
    final closing = store.close();
    answer.complete(1 << 40);
    expect(await created, isNull);
    await closing;
    expect(await files(dir), isEmpty);
  });

  test('free space is asked again after 64 MiB written', () async {
    var asked = 0;
    final store = await open(
      freeSpace: (_) async {
        asked++;
        return null;
      },
    );
    await store.settle();
    const chunk = 4 << 20;
    final copy = (await store.create(key('a'), info(17 * chunk)))!;
    for (var i = 0; i < 16; i++) {
      expect(asked, 1);
      expect(store.write(copy, i * chunk, Uint8List(chunk)), isTrue);
      await store.settle();
    }
    expect(asked, 2);
  });

  test('deleting a group while it is written leaves no file', () async {
    final pauses = Pauses();
    final store = await open(pauses: pauses);
    await put(store, 'other', 'kept');
    await put(store, 'done');
    final copy = (await store.create(key('a'), info()))!;
    final gate = pauses.hold('write');
    store.write(copy, 0, bytes(100));
    final commit = store.commit(copy);
    await gate.reached;

    final delete = store.deleteGroup(StreamRoute.cloud, 'source');
    await pumpEventQueue();
    expect(await store.create(key('new'), info()), isNull);
    gate.release();
    await delete;
    await commit;
    await store.settle();
    expect(await files(dir), hasLength(2));
    expect(store.lookup(key('other', 'kept')), isNotNull);
    expect(store.lookup(key('a')), isNull);

    await store.clear();
    expect(await files(dir), isEmpty);
    expect(await File('${dir.path}/.owner').exists(), isTrue);
    expect(await File('${dir.path}/.lock').exists(), isTrue);
  });

  test('a group of another owner is emptied before use', () async {
    final store = await open();
    Future<bool> claim(String owner) =>
        store.claimGroup(StreamRoute.cloud, 'source', owner);

    expect(await claim('webdav|host|me'), isTrue);
    await put(store, 'a');
    expect(await claim('webdav|host|me'), isTrue);
    expect(kept(store, ['a']), {'a'});
    final mark =
        (await Directory(dir.path)
                .list(recursive: true)
                .firstWhere((e) => e.path.endsWith('.group')))
            as File;
    expect(await mark.readAsString(), isNot(contains('host')));

    expect(await claim('webdav|elsewhere|me'), isTrue);
    expect(kept(store, ['a']), isEmpty);
    expect(await files(dir), hasLength(1));

    // Songs with no mark beside them are not trusted either.
    await put(store, 'b');
    await mark.delete();
    expect(await claim('webdav|elsewhere|me'), isTrue);
    expect(kept(store, ['b']), isEmpty);
  });

  test('the owner mark comes back with its folder', () async {
    final store = await open();
    Future<bool> claim() => store.claimGroup(StreamRoute.cloud, 'source', 'me');

    expect(await claim(), isTrue);
    await store.clear();
    await put(store, 'a');
    expect(await claim(), isTrue);
    expect(kept(store, ['a']), {'a'});

    await dir.delete(recursive: true);
    // Finds the folder gone and takes it again.
    expect(await claim(), isFalse);
    await put(store, 'b');
    expect(await claim(), isTrue);
    expect(kept(store, ['b']), {'b'});
  });

  test('a claim waits for a folder whose mark is being written', () async {
    final pauses = Pauses();
    final store = await open(pauses: pauses);
    Future<bool> claim() => store.claimGroup(StreamRoute.cloud, 'source', 'me');
    await claim();
    await store.clear();

    final gate = pauses.hold('mark');
    final created = store.create(key('a'), info());
    await gate.reached;
    final claimed = claim();
    // Real file work, so a claim that does not wait gets to look.
    for (var i = 0; i < 50; i++) {
      await dir.stat();
      await pumpEventQueue();
    }
    gate.release();

    expect(await claimed, isTrue);
    expect(await created, isNotNull);
    expect(store.lookup(key('a')), isNotNull);
  });

  test('claims of one group run one after the other', () async {
    final pauses = Pauses();
    final store = await open(pauses: pauses);
    Future<bool> claim(String owner) =>
        store.claimGroup(StreamRoute.cloud, 'source', owner);
    await claim('old');
    await put(store, 'a');

    pauses.hits.clear();
    final gate = pauses.hold('drop.json');
    final first = claim('new');
    await gate.reached;
    final second = claim('new');
    await pumpEventQueue();
    expect(pauses.hits.where((s) => s == 'claim'), hasLength(1));
    gate.release();
    expect(await first, isTrue);
    expect(await second, isTrue);
  });

  final deletions = <String, Future<bool> Function(StreamStore)>{
    'drop': (s) => s.drop(key('a')),
    'deleteGroup': (s) => s.deleteGroup(StreamRoute.cloud, 'source'),
    'sweepGroups': (s) => s.sweepGroups(StreamRoute.cloud, {}),
    'clear': (s) => s.clear(),
  };
  for (final MapEntry(key: name, value: delete) in deletions.entries) {
    test('$name asked during the scan waits for it', () async {
      var store = await open();
      await put(store, 'a');
      await store.close();
      final pauses = Pauses();
      final scan = pauses.hold('scan');
      store = StreamStore(dir, pause: pauses.call);
      addTearDown(store.close);
      await scan.reached;

      final deleted = delete(store);
      scan.release();
      expect(await deleted, isTrue);
      expect(await files(dir), isEmpty);
    });

    test('$name deletes after taking a lost folder back', () async {
      final store = await open();
      await put(store, 'a');
      await File('${dir.path}/.owner').writeAsString('other');

      expect(await delete(store), isTrue);
      expect(await files(dir), isEmpty);
      expect(store.lookup(key('a')), isNull);
    });
  }

  test('a copy is dropped only while it is the current one', () async {
    final store = await open();
    final old = await put(store, 'a');
    final next = await put(store, 'a');
    expect(await store.dropCopy(old), isTrue);
    expect(store.lookup(key('a')), same(next));

    await File('${dir.path}/.owner').writeAsString('other');
    expect(await store.dropCopy(next), isTrue);
    expect(store.lookup(key('a')), isNull);
    expect(await files(dir), isEmpty);
  });

  test('a deletion that did not happen says so', () async {
    final store = await open();
    await put(store, 'a');
    final json = (await files(dir)).firstWhere((f) => f.endsWith('.json'));
    await File('${dir.path}/$json').delete();
    await File('${dir.path}/$json/x').create(recursive: true);
    expect(await store.drop(key('a')), isFalse);

    await store.close();
    expect(await store.drop(key('a')), isFalse);
    expect(await store.clear(), isFalse);
  });

  test('a drop during which the folder is taken back still drops', () async {
    final pauses = Pauses();
    final store = await open(pauses: pauses);
    await put(store, 'a');
    final other = await put(store, 'b');
    final gate = pauses.hold('drop.json');
    final dropped = store.drop(key('a'));
    await gate.reached;

    await File('${dir.path}/.owner').delete();
    // Another song's work finds the folder lost and scans it again, while the
    // files of the dropped one are still there.
    await store.openReader(other).then((r) => r?.close());
    await store.create(key('c'), info());
    expect(store.lookup(key('a')), isNotNull);
    gate.release();

    expect(await dropped, isTrue);
    expect(store.lookup(key('a')), isNull);
  });

  Future<void> chmod(String mode, String path) async {
    final done = await Process.run('chmod', [mode, path]);
    expect(done.exitCode, 0);
  }

  test('data that cannot be deleted is reported', () async {
    final store = await open();
    await put(store, 'a');
    final data = (await files(dir)).firstWhere((f) => f.endsWith('.data'));
    await File('${dir.path}/$data').delete();
    await File('${dir.path}/$data/x').create(recursive: true);
    expect(await store.drop(key('a')), isFalse);
  });

  test('a source folder that cannot be deleted is reported', () async {
    final store = await open();
    await put(store, 'a');
    final group = Directory(
      '${dir.path}/${(await files(dir)).first.split('/').first}',
    );
    final locked = Directory('${group.path}/locked');
    await File('${locked.path}/x').create(recursive: true);
    await chmod('555', locked.path);
    addTearDown(() => chmod('755', locked.path));
    expect(await store.deleteGroup(StreamRoute.cloud, 'source'), isFalse);
    expect(await store.clear(), isFalse);
  });

  test(
    'a store folder that cannot be listed is not reported cleared',
    () async {
      final store = await open();
      await chmod('311', dir.path);
      addTearDown(() => chmod('755', dir.path));
      expect(await store.clear(), isFalse);
    },
  );

  test('a sweep takes only gone sources of its own route', () async {
    final store = await open();
    await put(store, 'a');
    await put(store, 'b', 'gone');
    final plugin = StreamKey(StreamRoute.plugin, 'gone', 'c');
    final copy = (await store.create(plugin, info()))!;
    store.write(copy, 0, bytes(10));
    await store.closeCopy(copy);

    await store.sweepGroups(StreamRoute.cloud, {'source'});
    expect(store.lookup(key('a')), isNotNull);
    expect(store.lookup(key('b', 'gone')), isNull);
    expect(store.lookup(plugin), isNotNull);
  });

  test('links and leftovers are deleted, strangers left alone', () async {
    var store = StreamStore(dir);
    await store.ready;
    await put(store, 'a');
    await store.close();
    final group = (await files(dir)).first.split('/').first;
    final item = 'f' * 64;
    final outside = File('${dir.path}/outside');
    final elsewhere = await Directory('${dir.path}/elsewhere').create();
    final linked = Link('${dir.path}/plugin-$item');
    await linked.create(elsewhere.path);
    for (final name in ['.owner', '$group/.group']) {
      if (await File('${dir.path}/$name').exists()) {
        await File('${dir.path}/$name').delete();
      }
      await Link('${dir.path}/$name').create(outside.path);
    }
    await outside.writeAsString('keep me');
    await Link('${dir.path}/$group/$item.json').create(outside.path);
    await File('${dir.path}/$group/$item.${'0' * 32}.data').writeAsString('x');
    await File('${dir.path}/$group/$item.${'0' * 32}.tmp').writeAsString('x');
    await File('${dir.path}/$group/note.txt').writeAsString('x');

    store = await open();
    expect(await outside.readAsString(), 'keep me');
    expect(await files(dir), hasLength(4));
    expect(await Link('${dir.path}/$group/$item.json').exists(), isFalse);
    expect(await Link('${dir.path}/$group/.group').exists(), isFalse);
    expect(await linked.exists(), isFalse);
    expect(await elsewhere.exists(), isTrue);
    expect(await File('${dir.path}/$group/note.txt').exists(), isTrue);
  });
}
