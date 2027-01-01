import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/database/row_uids.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/data/proxy/plugin_stream_cache.dart';
import 'package:hilody/src/playback/data/stream_cache/next_filler.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_entry_file.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../support/async_settle.dart';
import 'hls/support/hls_rig.dart';
import '../../playback/stream_cache/store_harness.dart';
import '../../playback/support/manual_open_clock.dart';
import 'support/impl_rig.dart';
import 'support/proxy_world.dart';
import 'support/sniff_bytes.dart';

const _limits = ProxyLimits(
  chunkBytes: 100 << 10,
  readBytes: 32 << 10,
  markerScan: 1024,
  maxTagBytes: 2048,
  minChunkProgress: 1,
  reconnectDelay: Duration(milliseconds: 5),
  reconnectDelayCap: Duration(milliseconds: 10),
  gateReuse: Duration.zero,
);

/// Small enough that a playback cut short is completed afterwards.
const _short = 300 << 10;

/// Too long to be completed after a playback that heard only its start.
const _long = 1400 << 10;

/// Ends a ranged GET: enough stored to be checked again.
const _heard = 150 << 10;

void main() {
  late Directory dir;
  late StreamStore store;
  late Map<String, Object?> config;
  late int configReads;

  /// Holds back the answer to a config read while set.
  Completer<void>? configGate;

  StreamStore open({int capBytes = 1 << 30}) =>
      StreamStore(dir, capBytes: capBytes, freeSpace: (_) async => null);

  PluginStreamCache cacheOf(StreamStore store, [NextFiller? filler]) =>
      PluginStreamCache(store, (_) async {
        configReads++;
        await configGate?.future;
        return config;
      }, filler: filler);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('hilody-plugin-stream-');
    config = {'quality': 'high', 'region': 'vn'};
    configReads = 0;
    configGate = null;
    store = open();
    await store.ready;
  });

  tearDown(() async {
    await store.close();
    dir.deleteSync(recursive: true);
  });

  Future<ImplRig> start({int size = _short}) async {
    final rig = await ImplRig.start(
      body: mp3Stream(size),
      limits: _limits,
      cache: cacheOf(store),
    );
    addTearDown(rig.close);
    return rig;
  }

  String uidOf(ImplRig rig) =>
      sourceUidForRemote(SourceKind.plugin, null, rig.w.installId);

  StreamKey keyOf(ImplRig rig, [String item = 'song-1']) =>
      StreamKey(StreamRoute.plugin, uidOf(rig), item);

  int storedOf(ImplRig rig, [String item = 'song-1']) =>
      store.lookup(keyOf(rig, item))?.ranges.length ?? 0;

  List<String> files() => [
    for (final e in dir.listSync(recursive: true))
      if (e is File && (e.path.endsWith('.data') || e.path.endsWith('.json')))
        e.path,
  ];

  /// Opens [item], reads [range] of it and lets go, then waits until the store
  /// holds at least [stored] bytes of it.
  Future<Uint8List> play(
    ImplRig rig, {
    String item = 'song-1',
    String? range,
    int stored = _short,
  }) async {
    final url = await rig.url(locator: item);
    final done = Completer<void>();
    expect(await rig.open(url, done.future), isNotNull);
    final (_, bytes) = await rig.get(url, range: range);
    await until(() => storedOf(rig, item) >= stored);
    done.complete();
    await until(() => rig.port.playthroughs.count == 0);
    await store.settle();
    return bytes;
  }

  test(
    'a song heard whole plays again with no script and no request',
    () async {
      final rig = await start();
      expect(await play(rig), rig.w.fixture.body);
      expect(rig.w.runner.calls, hasLength(1));
      final asked = rig.w.fixture.requests.length;
      expect(asked, greaterThan(1));

      expect(await play(rig), rig.w.fixture.body);
      expect(rig.w.runner.calls, hasLength(1));
      expect(rig.w.fixture.requests, hasLength(asked));

      final json = File(files().singleWhere((f) => f.endsWith('.json')));
      final entry = StreamEntryFile.decode(json.readAsBytesSync())!;
      expect(entry.info.trackUid, trackUid(uidOf(rig), 'song-1'));
      expect(entry.info.configSignature, hasLength(64));
      expect(json.readAsStringSync(), isNot(contains('high')));
    },
  );

  test('a row is told the song is stored only when an open would take the '
      'copy', () async {
    final rig = await start();
    Future<bool> stored() async =>
        ((await rig.port.urlFor(rig.ref())) as RemoteStream).cached;
    expect(await stored(), isFalse);
    await play(rig);
    expect(await stored(), isTrue);

    config = {'quality': 'low'};
    expect(await stored(), isFalse);
    config = {'region': 'vn', 'quality': 'high'};
    await store.setCap(0);
    expect(await stored(), isFalse);
  });

  /// A copy of [item] already in the store, without playing it.
  Future<void> keep(ImplRig rig, String item) async {
    final copy = (await store.create(
      keyOf(rig, item),
      StreamEntryInfo(
        trackUid: item,
        total: 100,
        format: 'mp3',
        configSignature: streamConfigSignature(config),
      ),
    ))!;
    store.write(copy, 0, Uint8List(100));
    await store.closeCopy(copy);
  }

  test('the next plugin song is downloaded ahead', () async {
    final ahead = ManualOpenClock();
    final filler = NextFiller(allowed: () => true, clock: ahead);
    addTearDown(filler.close);
    final rig = await ImplRig.start(
      body: mp3Stream(_short),
      limits: _limits,
      cache: cacheOf(store, filler),
    );
    addTearDown(rig.close);
    final url = await rig.url();
    final done = Completer<void>();
    expect(await rig.open(url, done.future), isNotNull);
    ahead.advance(filler.settle);
    await until(() => storedOf(rig) >= _short);
    await store.settle();

    final asked = rig.w.fixture.requests.length;
    expect((await rig.get(url)).$2, rig.w.fixture.body);
    expect(rig.w.fixture.requests, hasLength(asked));
    done.complete();
  });

  test('the songs of one plugin asked together read its config once', () async {
    final rig = await start();
    final items = [for (var i = 0; i < 50; i++) 'song-$i'];
    for (final item in items) {
      await keep(rig, item);
    }
    final gate = configGate = Completer<void>();

    final asked = [
      for (final item in items) rig.port.urlFor(rig.ref(locator: item)),
    ];
    await until(() => configReads > 0);
    await pumpEventQueue();
    gate.complete();
    final got = await Future.wait(asked);

    expect(got.where((p) => (p as RemoteStream).cached), hasLength(50));
    expect(configReads, 1);
  });

  test('a config that never answers leaves the song playable', () async {
    final clock = ManualOpenClock();
    final rig = await ImplRig.start(
      limits: _limits,
      clock: clock,
      cache: cacheOf(store),
    );
    addTearDown(rig.close);
    await keep(rig, 'song-1');
    final gate = configGate = Completer<void>();
    addTearDown(gate.complete);

    Playable? got;
    unawaited(rig.port.urlFor(rig.ref()).then((p) => got = p));
    await until(() => configReads == 1);
    clock.advance(_limits.readyWait);
    await until(() => got != null);
    expect((got! as RemoteStream).cached, isFalse);

    // The read that hangs is not the one the next ask waits for.
    configGate = null;
    expect((await rig.port.urlFor(rig.ref()) as RemoteStream).cached, isTrue);
  });

  test('a scan that does not end in time leaves the song playable', () async {
    await store.close();
    final pauses = Pauses();
    final scan = pauses.hold('scan');
    store = StreamStore(dir, pause: pauses.call);
    addTearDown(pauses.releaseAll);
    final clock = ManualOpenClock();
    final rig = await ImplRig.start(
      limits: _limits,
      clock: clock,
      cache: cacheOf(store),
    );
    addTearDown(rig.close);

    Playable? got;
    unawaited(rig.port.urlFor(rig.ref()).then((p) => got = p));
    await scan.reached;
    await pumpEventQueue();
    clock.advance(_limits.readyWait);
    await until(() => got != null);

    expect((got! as RemoteStream).cached, isFalse);
    expect(configReads, 0);
    scan.release();
    await store.ready;
  });

  test(
    'a song asked for while the store is still scanned waits for it',
    () async {
      final first = await start();
      await play(first);
      await store.close();

      final pauses = Pauses();
      final scan = pauses.hold('scan');
      store = StreamStore(dir, pause: pauses.call);
      addTearDown(pauses.releaseAll);
      final rig = await start();
      final asked = rig.port.urlFor(rig.ref());
      await scan.reached;
      scan.release();
      expect((await asked as RemoteStream).cached, isTrue);
    },
  );

  test('a stored song of a locked or removed plugin does not play', () async {
    final rig = await start();
    await play(rig);
    final url = await rig.url();

    rig.lock();
    expect(await rig.open(url), isNull);
    expect((await rig.port.failureOf(url))?.kind, RemoteFailureKind.proLocked);

    rig.w.locked = {};
    final done = Completer<void>();
    expect(await rig.open(url, done.future), isNotNull);
    done.complete();
    expect(files(), hasLength(2), reason: 'a lock keeps what is stored');

    await rig.w.remove();
    await until(() => rig.port.watcher.view(rig.w.installId) == null);
    expect(await rig.open(url), isNull);
    expect(
      (await rig.port.failureOf(url))?.kind,
      RemoteFailureKind.sourceRemoved,
    );
    await until(() => files().isEmpty);
  });

  test('another saved config fetches the song anew', () async {
    final rig = await start();
    await play(rig);
    final asked = rig.w.fixture.requests.length;

    // The same values in another order are the same config.
    config = {'region': 'vn', 'quality': 'high'};
    await play(rig);
    expect(rig.w.fixture.requests, hasLength(asked));

    config = {'region': 'vn', 'quality': 'low'};
    await play(rig);
    expect(rig.w.fixture.requests.length, greaterThan(asked));
    expect(rig.w.runner.calls, hasLength(2));
    // The plugin may hold the link of the old quality.
    expect(rig.w.runner.calls.last.input, containsPair('fresh', true));
  });

  test('a fresh run given up on is asked fresh again', () async {
    Future<ImplRig> app() => ImplRig.start(
      body: mp3Stream(_short),
      limits: _limits,
      cache: cacheOf(store),
    );
    var rig = await app();
    await play(rig);
    config = {'quality': 'low'};
    rig.w.runner.blockUntilCancelled(rig.w.installId, 'stream');
    final abandon = Completer<void>();
    final opening = rig.open(await rig.url(), abandon.future);
    await until(() => rig.w.runner.calls.length == 2);
    abandon.complete();
    expect(await opening, isNull);

    // The app starts again.
    await rig.close();
    await store.close();
    store = open();
    await store.ready;
    rig = await app();
    addTearDown(rig.close);
    expect(storedOf(rig), _short, reason: 'kept until replaced');

    // Back on the old setting it plays again, with no script.
    config = {'quality': 'high', 'region': 'vn'};
    await play(rig);
    expect(rig.w.runner.calls, isEmpty);

    config = {'quality': 'low'};
    await play(rig);
    expect(rig.w.runner.calls.single.input, containsPair('fresh', true));
    expect(rig.w.fixture.requests, isNotEmpty);
  });

  test('a half copy of another config is not continued', () async {
    final rig = await start(size: _long);
    await play(rig, range: 'bytes=0-${_heard - 1}', stored: _heard);
    final asked = rig.w.fixture.requests.length;
    config = {'quality': 'low'};

    await play(rig, stored: _long);

    expect(rig.w.fixture.requests[asked].range, startsWith('bytes=0-'));
  });

  /// A whole copy of `song-1` of the install [uid], made under another config.
  Future<StreamKey> outdated(String uid) async {
    final key = StreamKey(StreamRoute.plugin, uid, 'song-1');
    final copy = await store.create(
      key,
      const StreamEntryInfo(
        trackUid: 't',
        total: 4,
        format: 'mp3',
        configSignature: 'old',
      ),
    );
    store.writeHead(copy!, Uint8List(4));
    await store.closeCopy(copy);
    return key;
  }

  test('a copy of another config goes when the song is too large', () async {
    await store.close();
    store = open(capBytes: _short);
    await store.ready;
    final rig = await start();
    final key = await outdated(uidOf(rig));

    expect(await rig.open(await rig.url()), isNotNull);
    await store.settle();

    expect(store.lookup(key), isNull);
  });

  test('a copy of another config goes when the answer is HLS', () async {
    final rig = await HlsRig.start(cache: cacheOf(store));
    addTearDown(rig.close);
    final view = rig.w.watcher.view(rig.w.installId)!;
    final key = await outdated(view.sourceUid);

    await rig.opened();
    await store.settle();

    expect(store.lookup(key), isNull);
  });

  test('a half stored song is checked, then only the rest is asked', () async {
    final rig = await start(size: _long);
    await play(rig, range: 'bytes=0-${_heard - 1}', stored: _heard);
    final asked = rig.w.fixture.requests.length;

    expect(await play(rig, stored: _long), rig.w.fixture.body);
    final later = [
      for (final r in rig.w.fixture.requests.skip(asked)) r.range!,
    ];
    expect(later.first, 'bytes=${_heard - (64 << 10)}-${_heard - 1}');
    expect(later[1], startsWith('bytes=$_heard-'));
  });

  test('another file of the same size is not joined to a half copy', () async {
    final rig = await start(size: _long);
    await play(rig, range: 'bytes=0-${_heard - 1}', stored: _heard);
    final body = rig.w.fixture.body;
    // Payload bytes only, so it still passes as MP3.
    for (var i = 417 + 100; i < body.length; i += 417) {
      body[i] = 7;
    }

    expect(await play(rig, stored: _long), body);
  });

  test('a half copy with a rubbish start opens from upstream', () async {
    final rig = await start(size: _long);
    await play(rig, range: 'bytes=0-${_heard - 1}', stored: _heard);
    final data = File(files().singleWhere((f) => f.endsWith('.data')));
    // The bytes compared before the gap stay good.
    data.openSync(mode: FileMode.append)
      ..setPositionSync(0)
      ..writeFromSync(Uint8List(4096))
      ..closeSync();

    expect(await play(rig, stored: _long), rig.w.fixture.body);
  });

  test('a half copy whose file fails at open reads upstream', () async {
    final rig = await start(size: _long);
    await play(rig, range: 'bytes=0-${_heard - 1}', stored: _heard);
    final data = File(files().singleWhere((f) => f.endsWith('.data')));
    final asked = rig.w.fixture.requests.length;
    // Held at the check, after the copy was opened and compared bytes read.
    final head = rig.w.fixture.holdHead = Completer<void>();
    rig.w.fixture.holdFromIndex = asked;
    final url = await rig.url();
    final opening = rig.open(url);
    await until(() => rig.w.fixture.requests.length > asked);
    data.openSync(mode: FileMode.append)
      ..truncateSync(0)
      ..closeSync();
    head.complete();

    expect(await opening, isNotNull);
    expect((await rig.get(url)).$2, rig.w.fixture.body);
    expect(rig.w.runner.proxyFailures, isEmpty);
  });

  test('a link that expires mid song still stores the right bytes', () async {
    final rig = await start(size: _long);
    rig.w.scriptStream(url: '$streamUrl?sig=1');
    // The old link serves the open and one chunk, then it is dead.
    rig.w.fixture.forbidUnless(
      (r) => rig.w.fixture.requests.length <= 2 ? 'sig=2' : r.query,
      {'sig=2'},
    );
    final url = await rig.url();
    expect(await rig.open(url), isNotNull);
    rig.w.scriptStream(url: '$streamUrl?sig=2');

    final (_, bytes) = await rig.get(url);

    expect(bytes, rig.w.fixture.body);
    expect(rig.w.runner.calls, hasLength(2));
    await until(() => storedOf(rig) == _long);
  });

  for (final later in [false, true]) {
    final when = later ? 'on a later chunk' : 'on the first answer';
    test('no-store $when leaves no file of the song', () async {
      final rig = await start();
      rig.w.fixture.extraHeaders = (index) => [
        ('cache-control', 'max-age=60'),
        if (!later || index > 0) ('cache-control', 'no-store'),
      ];
      final url = await rig.url();
      expect(await rig.open(url), isNotNull);
      final (_, bytes) = await rig.get(url);
      expect(bytes, rig.w.fixture.body);
      rig.port.playthroughs.lookup(rig.w.key(url))!.end();
      await store.settle();
      expect(files(), isEmpty);
    });
  }

  test('another cache-control value does not stop storing', () async {
    final rig = await start();
    rig.w.fixture.extraHeaders = (_) => [('cache-control', 'max-age=60')];
    await play(rig);
    expect(files(), hasLength(2));
  });

  test(
    'the end of a nearly whole song is fetched with the same link',
    () async {
      final rig = await start();
      await play(rig, range: 'bytes=0-${_heard - 1}', stored: _heard);
      await until(() => storedOf(rig) == _short);
      expect(rig.w.runner.calls, hasLength(1));
    },
  );

  test('a refused end of a song asks for no new link', () async {
    final rig = await start();
    final url = await rig.url();
    final done = Completer<void>();
    expect(await rig.open(url, done.future), isNotNull);
    await rig.get(url, range: 'bytes=0-${_heard - 1}');
    await until(() => storedOf(rig) >= _heard);
    final asked = rig.w.fixture.requests.length;
    rig.w.fixture.failStatus(403);

    done.complete();
    await until(() => rig.w.fixture.requests.length > asked);
    await until(() => rig.port.playthroughs.count == 0);
    await store.settle();

    expect(rig.w.runner.calls, hasLength(1));
    expect(storedOf(rig), lessThan(_short));
  });

  test('the background opener refuses a gone or locked plugin', () async {
    final rig = await start(size: _long);
    final url = await rig.url();
    expect(await rig.open(url), isNotNull);
    // Held here: the playthrough and its session end with the plugin.
    final background = rig.port.playthroughs
        .lookup(rig.w.key(url))!
        .cacheSession!
        .background!;
    Future<bool> asks() async {
      final before = rig.w.fixture.requests.length;
      final result = await background.open(
        UpstreamTarget(Uri(), const {}),
        0,
        1023,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 10),
      );
      if (result case Ok(value: final ChunkOpen chunk)) {
        await chunk.handle.close();
      }
      return rig.w.fixture.requests.length > before;
    }

    expect(await asks(), isTrue);
    rig.lock();
    expect(await asks(), isFalse, reason: 'locked');
    rig.w.locked = {};
    rig.w.lockError = StateError('no answer');
    expect(await asks(), isFalse, reason: 'lock unknown');
    rig.w.lockError = null;
    expect(await asks(), isTrue);
    // The playback's own watcher is the one asked, so wait for it.
    int? installedAt() => rig.port.watcher.view(rig.w.installId)?.installedAt;
    final old = installedAt();
    await rig.w.reinstall();
    await until(() => (installedAt() ?? old) != old);
    expect(await asks(), isFalse, reason: 'installed again');
    await rig.w.remove();
    await until(() => installedAt() == null);
    expect(await asks(), isFalse, reason: 'removed');
  });

  test('a new link to another file is not joined to the copy', () async {
    final rig = await start(size: _long);
    final body = rig.w.fixture.body;
    final original = Uint8List.fromList(body);
    rig.w.scriptStream(url: '$streamUrl?sig=1');
    rig.w.fixture.forbidUnless(
      (r) => rig.w.fixture.requests.length <= 2 ? 'sig=2' : r.query,
      {'sig=2'},
    );
    final url = await rig.url();
    expect(await rig.open(url), isNotNull);
    rig.w.runner.on(rig.w.installId, 'stream', (_, _) {
      // Same size, other payload bytes.
      for (var i = 417 + 100; i < body.length; i += 417) {
        body[i] = 7;
      }
      return RunOk(
        jsonEncode({'url': '$streamUrl?sig=2', 'mimeType': 'audio/mpeg'}),
      );
    });

    final (_, bytes) = await rig.get(url);
    await store.settle();

    expect(rig.w.runner.calls, hasLength(2));
    expect(bytes, hasLength(_long));
    expect(bytes, isNot(original));
    expect(store.lookup(keyOf(rig)), isNull);
  });

  test('no-store on the check of a half copy stores nothing', () async {
    final rig = await start(size: _long);
    await play(rig, range: 'bytes=0-${_heard - 1}', stored: _heard);
    final asked = rig.w.fixture.requests.length;
    rig.w.fixture.extraHeaders = (_) => [('cache-control', 'no-store')];
    final url = await rig.url();
    expect(await rig.open(url), isNotNull);

    expect((await rig.get(url)).$2, rig.w.fixture.body);
    // The dropped copy is not read: the song starts again from upstream.
    expect(rig.w.fixture.requests[asked + 1].range, startsWith('bytes=0-'));
    rig.port.playthroughs.lookup(rig.w.key(url))!.end();
    await store.settle();
    expect(files(), isEmpty);
  });

  test('a stored file that fails mid song is dropped and said once', () async {
    final rig = await start();
    await play(rig);
    final url = await rig.url();
    expect(await rig.open(url), isNotNull);
    final data = File(files().singleWhere((f) => f.endsWith('.data')));
    data.openSync(mode: FileMode.append)
      ..truncateSync(40 << 10)
      ..closeSync();

    // The body is cut short of its length.
    await rig.get(url).then((_) {}, onError: (Object _) {});
    expect(rig.w.runner.proxyFailures, isEmpty);
    expect(rig.port.dropCached(url), isTrue);
    expect(rig.port.dropCached(url), isFalse);
    await store.settle();
    expect(store.lookup(keyOf(rig)), isNull);

    // The reload reads upstream, and is not blamed on a copy again.
    final asked = rig.w.fixture.requests.length;
    expect(await rig.open(url), isNotNull);
    expect(rig.w.fixture.requests.length, greaterThan(asked));
    expect(rig.port.dropCached(url), isFalse);
  });

  test('only a copy of an earlier playback is blamed', () async {
    final rig = await start();
    final url = await rig.url();
    final first = Completer<void>();
    expect(await rig.open(url, first.future), isNotNull);
    expect(rig.port.dropCached(url), isFalse, reason: 'just fetched');
    await rig.get(url);
    await until(() => storedOf(rig) == _short);
    first.complete();
    await until(() => rig.port.playthroughs.count == 0);

    expect(await rig.open(url), isNotNull);
    rig.lock();
    expect((await rig.get(url)).$1, 404);
    expect(rig.port.dropCached(url), isFalse, reason: 'the lock is to blame');
    rig.w.locked = {};
    expect(await rig.open(url), isNotNull);
    expect(rig.port.dropCached(url), isTrue);
  });

  test('a cache that is off reads no config and stores nothing', () async {
    await store.close();
    store = open(capBytes: 0);
    await store.ready;
    final rig = await start();
    final url = await rig.url();
    expect(await rig.open(url), isNotNull);
    await rig.get(url);
    await store.settle();
    expect(configReads, 0);
    expect(files(), isEmpty);
  });

  test('an HLS stream is not stored', () async {
    final rig = await HlsRig.start(cache: cacheOf(store));
    addTearDown(rig.close);
    final url = await rig.opened();
    expect((await rig.get(url)).status, 200);
    await store.settle();
    expect(files(), isEmpty);
    expect(rig.w.playthroughs.lookup(rig.w.key(url))!.cacheSession, isNull);
  });

  test('an HLS next song is not downloaded ahead', () async {
    final ahead = ManualOpenClock();
    final filler = NextFiller(allowed: () => true, clock: ahead);
    addTearDown(filler.close);
    final rig = await HlsRig.start(cache: cacheOf(store, filler));
    addTearDown(rig.close);
    final url = await rig.opened();
    // The open itself fetches the first segment ahead.
    await until(() => rig.up.requests.any((r) => r.path.startsWith('/seg/')));
    await store.settle();
    // The filler does see the stream, as it does a progressive one.
    final next = rig.w.playthroughs.lookup(rig.w.key(url))!;
    expect(next.filler, same(filler));
    final asked = rig.up.requests.length;

    ahead.advance(filler.settle);
    await pumpEventQueue();
    await store.settle();
    expect(rig.up.requests, hasLength(asked));
    expect(files(), isEmpty);
  });

  group('songs of plugins that are not installed', () {
    Future<StreamKey> left(String uid) async {
      final key = StreamKey(StreamRoute.plugin, uid, 'song-1');
      final copy = await store.create(
        key,
        const StreamEntryInfo(trackUid: 't', total: 4, format: 'mp3'),
      );
      store.writeHead(copy!, Uint8List(4));
      await store.closeCopy(copy);
      return key;
    }

    test('go when the app starts', () async {
      final gone = await left('src:gone');
      final rig = await start();
      await until(() => store.lookup(gone) == null);

      await play(rig);
      final other = StreamKey(StreamRoute.cloud, 'src:cloud', 'song-1');
      expect(await store.create(other, _info), isNotNull);
      // Removing another plugin runs the same sweep.
      final second = await rig.w.installAnother();
      await until(() => rig.port.watcher.view(second) != null);
      final again = await left('src:gone-later');
      await rig.w.rows.remove(second);
      await until(() => store.lookup(again) == null);
      await store.settle();
      expect(store.lookup(keyOf(rig)), isNotNull, reason: 'still installed');
      expect(store.lookup(other), isNotNull, reason: 'not a plugin');
    });

    test('stay while the installed plugins are not known', () async {
      final kept = await left('src:gone');
      final rig = await ImplRig.start(
        rows: (w) => SilentRows(w.db),
        cache: cacheOf(store),
      );
      await rig.close();
      await store.settle();
      expect(store.lookup(kept), isNotNull);
    });
  });
}

const _info = StreamEntryInfo(trackUid: 't', total: 4, format: 'mp3');
