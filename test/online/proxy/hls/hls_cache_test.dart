import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/online/data/proxy/hls/flat_layout.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_adopt.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_aes.dart';
import 'package:hilody/src/online/data/proxy/plugin_stream_cache.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';
import 'package:hilody/src/playback/data/stream_cache/next_filler.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:path/path.dart' as p;

import '../../../playback/stream_cache/store_harness.dart';
import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_rig.dart';
import 'support/hls_upstream.dart';

const _segments = 4;

/// What a heard segment takes on disk: itself and its `free` header.
int _onDisk(int k) => segmentBytes(k, strip: true).length + 8;

void main() {
  late Directory dir;
  late StreamStore store;
  late HlsRig rig;
  final logs = RigLogs();

  StreamStore open({int capBytes = 1 << 30, Pauses? pauses}) => StreamStore(
    dir,
    capBytes: capBytes,
    freeSpace: (_) async => null,
    pause: pauses?.call,
  );

  Future<void> start({NextFiller? filler}) async {
    rig = await HlsRig.start(
      segments: _segments,
      cache: PluginStreamCache(store, (_) async => {}, filler: filler),
    );
  }

  setUp(() async {
    logs.start();
    dir = Directory.systemTemp.createTempSync('hilody-hls-cache-');
    store = open();
    await store.ready;
  });

  tearDown(() async {
    await rig.close();
    await store.close();
    dir.deleteSync(recursive: true);
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  StreamKey key() => StreamKey(
    StreamRoute.plugin,
    rig.w.watcher.view(rig.w.installId)!.sourceUid,
    'song-1',
  );

  List<File> data() => [
    for (final e in dir.listSync(recursive: true))
      if (e is File && p.extension(e.path) == '.data') e,
  ];

  FlatLayout layoutOf(Uri u) =>
      rig.w.playthroughs.lookup(rig.w.key(u))!.hls!.layout;

  bool slotStored(FlatLayout l, int k) =>
      store.lookup(key())?.ranges.availableEnd(l.slotStart(k)) != null;

  /// Opens the song, reads [range] of it (from the layout) and lets go.
  Future<({Uint8List body, FlatLayout? layout})> play([
    String Function(FlatLayout l)? range,
  ]) async {
    final url = rig.url();
    final done = Completer<void>();
    expect(await rig.w.open(url, done), isNotNull);
    final p = rig.w.playthroughs.lookup(rig.w.key(url))!;
    final layout = p.hls?.layout;
    final answer = await rig.get(url, range: range?.call(layout!));
    expect(answer.cut, isFalse);
    final session = p.cacheSession;
    done.complete();
    await until(() => rig.w.playthroughs.count == 0);
    await session?.filled;
    await store.settle();
    return (body: answer.body, layout: layout);
  }

  test('a song heard whole is stored byte for byte, counting only what was '
      'written, and plays again with no script and no request', () async {
    await start();
    final first = await play();
    final layout = first.layout!;

    expect(store.whole(key()), isNotNull);
    expect(data().single.readAsBytesSync(), first.body);
    expect(
      store.totalBytes,
      layout.initLength +
          [for (var k = 0; k < _segments; k++) _onDisk(k)]
              .reduce((a, b) => a + b),
    );
    final asked = rig.up.requests.length;
    final runs = rig.w.runner.calls.length;

    final again = await play();
    expect(again.layout, isNull, reason: 'served as a plain file');
    expect(again.body, first.body);
    final url = rig.url();
    final done = Completer<void>();
    expect(await rig.w.open(url, done), isNotNull);
    final from = layout.slotStart(2) + 5;
    final seek = await rig.get(url, range: 'bytes=$from-${from + 999}');
    expect(seek.body, first.body.sublist(from, from + 1000));
    done.complete();
    expect(rig.up.requests, hasLength(asked));
    expect(rig.w.runner.calls, hasLength(runs));
  });

  test('the segment fetched at open is stored though never asked', () async {
    await start();
    final url = await rig.opened();
    final layout = layoutOf(url);

    await until(() => slotStored(layout, 0));

    expect(slotStored(layout, 1), isFalse);
  });

  test('a half stored song is read from the network again, completes the '
      'same copy and is never completed by a download', () async {
    final filler = NextFiller(allowed: () => true, clock: ManualOpenClock());
    addTearDown(filler.close);
    await start(filler: filler);
    final first = await play((l) => 'bytes=${l.slotStart(2)}-');
    final layout = first.layout!;
    final code = store.lookup(key())!.code;
    expect(slotStored(layout, 1), isFalse);
    expect(store.whole(key()), isNull);
    expect(rig.up.hits('/media.m3u8'), 1, reason: 'no download afterwards');

    await play();

    expect(rig.up.hits('/media.m3u8'), 2);
    expect(rig.up.hits('/seg/2.m4s'), 2);
    expect(store.whole(key())!.code, code);
  });

  test('a half copy that starts otherwise is replaced', () async {
    await start();
    final first = await play((l) => 'bytes=0-${l.slotStart(1) - 1}');
    final code = store.lookup(key())!.code;
    // The same slot sizes and total, other durations in the index.
    rig.up.text(
      '/media.m3u8',
      mediaText(segments: _segments, seconds: '10.001'),
    );

    final next = await play();

    expect(next.layout!.total, first.layout!.total);

    expect(store.whole(key())!.code, isNot(code));
    expect(data().single.readAsBytesSync(), next.body);
  });

  test('a half copy whose segment now differs is dropped', () async {
    await start();
    await play((l) => 'bytes=0-${l.slotStart(1) - 1}');
    expect(store.lookup(key()), isNotNull);
    rig.up.put('/seg/0.m4s', segmentBytes(0, frames: 6));

    await play();

    expect(store.lookup(key()), isNull);
  });

  test('a refused segment leaves its slot unmarked', () async {
    await start();
    rig.up.text('/seg/2.m4s', 'junk');
    final url = await rig.opened();
    final layout = layoutOf(url);

    expect((await rig.get(url)).cut, isTrue);
    await until(() => slotStored(layout, 1));
    await store.settle();

    expect(slotStored(layout, 2), isFalse);
    expect(store.whole(key()), isNull);
  });

  test('an encrypted stream writes nothing', () async {
    await start();
    final secret = Uint8List(16)..fillRange(0, 16, 7);
    rig.up.text(
      '/media.m3u8',
      mediaText(
        segments: _segments,
        extra: '#EXT-X-KEY:METHOD=AES-128,URI="key"\n',
      ),
    );
    rig.up.put('/key', secret);
    for (var k = 0; k < _segments; k++) {
      rig.up.put(
        '/seg/$k.m4s',
        encryptAes128Cbc(secret, hlsIv(k), segmentBytes(k)),
      );
    }

    await play();

    expect(rig.up.hits('/key'), 1);
    expect(data(), isEmpty);
  });

  test('a playlist without an end writes nothing', () async {
    await start();
    rig.up.text('/media.m3u8', mediaText(endlist: false));

    expect(await rig.w.open(rig.url()), isNull);
    await store.settle();

    expect(data(), isEmpty);
  });

  for (final path in ['/media.m3u8', '/init.mp4', '/seg/1.m4s']) {
    test('no-store on $path keeps nothing', () async {
      await start();
      rig.up.cacheControl[path] = 'private, no-store';

      await play();

      expect(store.lookup(key()), isNull);
    });
  }

  test('a refresh that finds another layout drops the copy', () async {
    await start();
    final url = await rig.opened();
    final playing = rig.w.playthroughs.lookup(rig.w.key(url))!;
    await until(() => slotStored(layoutOf(url), 0));
    Future<void> refresh() async {
      await adoptHls(
        playing,
        client: rig.up.client,
        limits: hlsRigLimits,
        clock: const SystemOpenClock(),
      )(
        playing.answer!,
        view: rig.w.watcher.view(rig.w.installId)!,
        deadline: DateTime.now().add(const Duration(seconds: 5)),
        cancel: CancelToken(),
      );
      await store.settle();
    }

    await refresh();
    expect(store.lookup(key()), isNotNull, reason: 'the same layout');
    rig.up.text('/media.m3u8', mediaText(segments: 3));
    await refresh();

    expect(store.lookup(key()), isNull);
  });

  test('a store that hangs delays nothing and catches up', () async {
    await store.close();
    final pauses = Pauses();
    store = open(pauses: pauses);
    addTearDown(pauses.releaseAll);
    await store.ready;
    await start();
    final create = pauses.hold('create');
    final url = rig.url();
    expect(await rig.w.open(url), isNotNull);

    expect((await rig.get(url)).body.length, layoutOf(url).total);
    await create.reached;
    create.release();

    await until(() => store.whole(key()) != null);
  });

  test('a stored copy that lost its end is read from the network', () async {
    await start();
    final first = await play();
    final runs = rig.w.runner.calls.length;
    data().single.openSync(mode: FileMode.append)
      ..truncateSync(10)
      ..closeSync();

    final again = await play();

    expect(again.body, first.body);
    expect(rig.w.runner.calls.length, runs + 1);
  });

  test('the limit counts the bytes written, not the padded length', () async {
    await store.close();
    store = open(capBytes: 100000);
    await store.ready;
    await start();

    final first = await play();

    expect(first.body.length, greaterThan(100000));
    expect(store.whole(key()), isNotNull);
  });

  test('a song that grows past the limit is not kept', () async {
    await store.close();
    // Room for the head and one slot, in the half of the limit a song gets.
    await start();
    final url = await rig.opened();
    final head = layoutOf(url).initLength;
    await rig.close();
    store = open(capBytes: 2 * (head + _onDisk(0)));
    await store.ready;
    await start();

    await play();

    expect(store.lookup(key()), isNull);
  });

  test('a limit of zero writes nothing', () async {
    await store.close();
    store = open(capBytes: 0);
    await store.ready;
    await start();

    await play();

    expect(data(), isEmpty);
  });
}
