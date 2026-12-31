import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/data/mpv_options.dart';
import 'package:hilody/src/playback/data/remote_load_hook.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:logging/logging.dart';

import '../support/controller_harness.dart';
import '../support/manual_open_clock.dart';

/// A small scripted mpv: loadfile / append / stop / remove, properties set
/// by the engine are readable back (a list option without its brackets).
class _Mpv implements MpvConsole {
  final commands = <List<String>>[];
  final props = <String, String>{'keep-open': 'yes'};
  final ids = <int>[];
  int playingPos = -1;
  bool idle = true;
  bool eofReached = false;
  bool breakPins = false;
  double? duration = 180.0;

  /// Property writes that throw once, by name; an append that throws once.
  final failSetOnce = <String>{};
  bool failAppendOnce = false;
  bool failPlaylistNextOnce = false;

  /// The playing entry reaches its end as soon as an append lands.
  bool eofOnAppend = false;

  /// While set, every mpv call waits for it (a blocked command chain).
  Completer<void>? gate;
  int _nextId = 10;

  List<List<String>> get loads =>
      commands.where((c) => c.first == 'loadfile').toList();

  @override
  Future<void> command(List<String> args) async {
    await gate?.future;
    if (args.length == 3 && args[2] == 'append' && failAppendOnce) {
      failAppendOnce = false;
      throw StateError('append failed');
    }
    if (args.length == 1 &&
        args[0] == 'playlist-next' &&
        failPlaylistNextOnce) {
      failPlaylistNextOnce = false;
      throw StateError('playlist-next failed');
    }
    commands.add(args);
    switch (args) {
      case ['loadfile', _, 'replace']:
        ids
          ..clear()
          ..add(_nextId++);
        playingPos = 0;
        idle = false;
        eofReached = false;
      case ['loadfile', _, 'append']:
        ids.add(_nextId++);
        if (eofOnAppend) eofReached = true;
      case ['playlist-remove', final i]:
        final idx = int.parse(i);
        ids.removeAt(idx);
        if (idx < playingPos) playingPos--;
      case ['stop']:
        ids.clear();
        playingPos = -1;
        idle = true;
    }
  }

  @override
  Future<String> get(String name) async {
    await gate?.future;
    switch (name) {
      case 'playlist-playing-pos':
        return '$playingPos';
      case 'playlist-count':
        return '${ids.length}';
      case 'idle-active':
        return idle ? 'yes' : 'no';
      case 'eof-reached':
        return eofReached ? 'yes' : 'no';
      case 'duration':
        final d = duration;
        if (d == null) throw StateError('duration unavailable');
        return '$d';
      case 'file-local-options/demuxer-lavf-o':
        if (breakPins) return 'protocol_whitelist=file';
        return (props[name] ?? '').replaceAll('[', '').replaceAll(']', '');
    }
    final m = RegExp(r'^playlist/(\d+)/id$').firstMatch(name);
    if (m != null) {
      final i = int.parse(m.group(1)!);
      if (i < 0 || i >= ids.length) throw StateError('out of range: $i');
      return '${ids[i]}';
    }
    final v = props[name];
    if (v == null) throw StateError('unavailable: $name');
    return v;
  }

  @override
  Future<void> set(String name, String value) async {
    await gate?.future;
    if (failSetOnce.remove(name)) throw StateError('set failed: $name');
    props[name] = value;
  }
}

/// A port whose answers the test releases; abandon signals are recorded.
class _Port implements RemotePlayback {
  final answers = <Uri, Completer<RemoteOpenOptions?>>{};
  final abandoned = <Uri, bool>{};

  /// Per call, in order, so a repeated URL keeps each call's own signal.
  final abandonedByCall = <Uri, List<bool>>{};
  final calls = <Uri>[];

  void answer(
    String url, [
    RemoteOpenOptions? o = const RemoteOpenOptions('mp3'),
  ]) => answers[Uri.parse(url)]!.complete(o);

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) {
    calls.add(uri);
    this.abandoned[uri] = false;
    final signals = abandonedByCall.putIfAbsent(uri, () => []);
    final i = signals.length;
    signals.add(false);
    unawaited(
      abandoned.then((_) {
        this.abandoned[uri] = true;
        signals[i] = true;
      }),
    );
    return (answers[uri] = Completer<RemoteOpenOptions?>()).future;
  }

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async =>
      const Unplayable(UnplayableReason.remote);

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async => null;

  @override
  RemoteFailure? startLost(Uri uri) => null;

  @override
  void prepare(Uri uri) {}

  @override
  bool dropCached(Uri uri) => false;
}

EngineToken _tok(int id, [int handoff = 1]) =>
    EngineToken(entryId: id, generation: 1, handoff: handoff);

EngineMedia _local(int id, String name, {int handoff = 1}) =>
    EngineMedia(_tok(id, handoff), '/music/$name');

EngineMedia _remote(int id, String url, {int handoff = 1}) =>
    EngineMedia.remote(_tok(id, handoff), url);

const _a = 'http://127.0.0.1:4000/tok/a.mp3';
const _b = 'http://127.0.0.1:4000/tok/b.mp3';
const _c = 'http://127.0.0.1:4000/tok/c.mp3';

/// Lets queued microtasks and zero-delay work run; no real time passes.
Future<void> _settle() => pumpEventQueue(times: 60);

const _grace = Duration(milliseconds: 300);
const _wait = Duration(seconds: 46);

void main() {
  late _Mpv mpv;
  late _Port port;
  late MediaKitEngine engine;
  late ManualOpenClock clock;
  late List<EngineEvent> events;

  /// The grace of a current open passes and the port is called.
  Future<void> passGrace() async {
    await _settle();
    clock.advance(_grace);
    await _settle();
  }

  setUp(() {
    mpv = _Mpv();
    port = _Port();
    clock = ManualOpenClock();
    engine = MediaKitEngine(
      mpv: mpv,
      remote: port,
      coordinator: RemoteOpenCoordinator(
        port.openOptionsFor,
        grace: _grace,
        wait: _wait,
        clock: clock,
      ),
      disposeBound: const Duration(milliseconds: 50),
    );
    events = [];
    engine.events.listen(events.add);
  });

  tearDown(() => engine.dispose());

  const fileSpeed = 'file-local-options/speed';

  test('the hook pins the file that came with a format, and only it', () async {
    const pin = 'file-local-options/demuxer-lavf-format';
    Future<String?> pinnedFor(String path) async {
      mpv.props.remove(pin);
      mpv.props['path'] = path;
      await engine.runLoadHookForTest();
      return mpv.props[pin];
    }

    EngineMedia copy(int id, String name, String format, {int handoff = 1}) =>
        EngineMedia(_tok(id, handoff), '/data/offline/$name', format: format);

    await engine.load(
      copy(1, '1 a.flac', 'flac'),
      next: copy(2, '2.ogg', 'ogg', handoff: 2),
      play: false,
    );
    expect(await pinnedFor('/data/offline/1 a.flac'), 'flac');
    expect(await pinnedFor('file:///data/offline/1%20a.flac'), 'flac');
    expect(await pinnedFor('/data/offline/2.ogg'), 'ogg');
    expect(await pinnedFor('/music/own.flac'), isNull);

    // mpv may still be opening the replaced next.
    await engine.setNext(copy(3, '3.wav', 'wav', handoff: 3));
    expect(await pinnedFor('/data/offline/2.ogg'), 'ogg');
    expect(await pinnedFor('/data/offline/3.wav'), 'wav');
  });

  test('a copy under a folder named with "%20" is still pinned', () async {
    const pin = 'file-local-options/demuxer-lavf-format';
    var id = 0;
    for (final path in [
      '/home/a%20b/my music/offline/1.flac',
      '/home/a%20b/nhạc của tôi/offline/2.flac',
    ]) {
      id++;
      await engine.load(
        EngineMedia(_tok(id, id), path, format: 'flac'),
        play: false,
      );
      for (final said in [path, Uri.file(path).toString()]) {
        mpv.props.remove(pin);
        mpv.props['path'] = said;
        await engine.runLoadHookForTest();
        expect(mpv.props[pin], 'flac', reason: said);
      }
    }
  });

  test(
    'H1: a speed change while the remote current waits survives its hook',
    () async {
      await engine.load(_remote(1, _a), play: true);
      await passGrace();
      await engine.setSpeed(1.5);
      expect(mpv.loads, isEmpty);
      port.answer(_a);
      await _settle();
      mpv.props['path'] = _a;
      expect(await engine.runLoadHookForTest(), HookOutcome.pinned);
      await _settle();
      expect(mpv.props[fileSpeed], '1.5');
      expect(mpv.props['speed'], '1.5');
    },
  );

  test('H1: a waiting remote next takes the latest next speed', () async {
    await engine.load(_local(1, 'a.flac'), play: true);
    await engine.setNext(_remote(2, _b));
    await engine.setSpeed(0.75, next: 1.5);
    port.answer(_b);
    await _settle();
    mpv.props['path'] = _b;
    expect(await engine.runLoadHookForTest(), HookOutcome.pinned);
    expect(mpv.props[fileSpeed], '1.5');
    expect(mpv.props['speed'], '0.75');
  });

  test(
    'H1: the local hook sees the call even before its command runs',
    () async {
      await engine.load(_local(1, 'bài một.flac'), play: true);
      mpv.props['path'] = '/music/bài một.flac';
      // A command already inside the chain waits while the hook runs.
      final gate = mpv.gate = Completer<void>();
      final blocked = engine.setVolume(20);
      await _settle();
      mpv.gate = null;
      final sent = engine.setSpeed(1.5);
      try {
        expect(await engine.runLoadHookForTest(), HookOutcome.local);
        expect(mpv.props[fileSpeed], '1.5');
        expect(mpv.props['speed'], isNull);
      } finally {
        gate.complete();
        await blocked;
        await sent;
      }
      expect(mpv.props['speed'], '1.5');
    },
  );

  test('promotion repairs a failed speed pin in the mpv console', () async {
    final h = await Harness.create(playbackEngine: engine);
    addTearDown(h.close);
    await h.play(start: 1);
    await h.settle();
    await h.c.setSongSpeed(h.tracks[1], on: true);
    await h.c.setSpeed(1.75);
    await h.c.previous();
    await h.settle();
    mpv.props['speed'] = '1.0';
    mpv.props['path'] = mpv.loads.last[1];
    mpv.failSetOnce.add(fileSpeed);
    expect(await engine.runLoadHookForTest(), HookOutcome.local);
    expect(mpv.failSetOnce, isEmpty);
    expect(mpv.props['speed'], '1.0');
    mpv.playingPos = 1;
    await engine.poll();
    await h.settle();
    expect(h.c.queueState.current, 1);
    expect(mpv.props['speed'], '1.75');
    expect(events.whereType<EngineFailed>(), isEmpty);
  });

  test('a failed speed write never refuses a pinned remote', () async {
    await engine.load(_remote(1, _a), play: true);
    await passGrace();
    port.answer(_a);
    await _settle();
    mpv.props['path'] = _a;
    mpv.failSetOnce.add(fileSpeed);
    expect(await engine.runLoadHookForTest(), HookOutcome.pinned);
    expect(mpv.failSetOnce, isEmpty);
    expect(mpv.props['stream-open-filename'], isNull);
    expect(events.whereType<EngineFailed>(), isEmpty);
  });

  test('a refused remote never gets a file speed', () async {
    await engine.load(_remote(1, _a), play: true);
    await passGrace();
    port.answer(_a);
    await _settle();
    mpv.props['path'] = _a;
    mpv.breakPins = true;
    expect(await engine.runLoadHookForTest(), HookOutcome.refused);
    expect(mpv.props[fileSpeed], isNull);
  });

  test(
    'commands never queue behind a waiting open; then the raw loadfile',
    () async {
      await engine.load(
        _remote(1, _a),
        play: true,
        start: const Duration(seconds: 12),
      );
      await passGrace();
      expect(port.calls, [Uri.parse(_a)]);
      expect(mpv.loads, isEmpty, reason: 'no loadfile before the options');

      // The port has not answered: none of these waits for it.
      await engine.pause();
      await engine.seek(const Duration(seconds: 30));
      await engine.setVolume(50);
      await engine.play();
      expect(
        events.whereType<EngineSeeked>().single.position,
        const Duration(seconds: 30),
      );
      expect(mpv.loads, isEmpty);

      port.answer(_a);
      await _settle();
      expect(mpv.loads, [
        ['loadfile', _a, 'replace'],
      ]);
      expect(mpv.commands.where((c) => c.first == 'seek'), isEmpty);
      expect(mpv.props['pause'], 'no', reason: 'play() during the wait');

      mpv.props['path'] = _a;
      expect(await engine.runLoadHookForTest(), HookOutcome.pinned);
      expect(mpv.props['file-local-options/demuxer-lavf-format'], 'mp3');
      expect(mpv.props['file-local-options/start'], '30.000');
      await pumpEventQueue();
      expect(events.whereType<EngineLoaded>(), hasLength(1));
    },
  );

  test('the engine hands its remoteCache to the load hook', () async {
    final capped = MediaKitEngine(
      mpv: mpv,
      remote: port,
      remoteCache: const {'demuxer-max-bytes': 524288},
      coordinator: RemoteOpenCoordinator(
        port.openOptionsFor,
        grace: _grace,
        wait: _wait,
        clock: clock,
      ),
      disposeBound: const Duration(milliseconds: 50),
    );
    addTearDown(capped.dispose);
    await capped.load(_remote(1, _a), play: true);
    await passGrace();
    port.answer(_a);
    await _settle();
    mpv.props['path'] = _a;
    expect(await capped.runLoadHookForTest(), HookOutcome.pinned);
    expect(mpv.props['file-local-options/demuxer-max-bytes'], '524288');
  });

  test('null options: EngineFailed without a code, no loadfile', () async {
    await engine.load(_remote(1, _a), play: true);
    await passGrace();
    port.answer(_a, null);
    await _settle();
    final f = events.whereType<EngineFailed>().single;
    expect(f.token, _tok(1));
    expect(f.code, isNull);
    expect(mpv.loads, isEmpty);
  });

  test(
    'a start that fails before the slot completes the abandon signal',
    () async {
      await engine.load(_remote(1, _a), play: true);
      await passGrace();
      expect(port.abandoned[Uri.parse(_a)], isFalse);
      mpv.failSetOnce.add('pause');
      port.answer(_a);
      await _settle();
      expect(events.whereType<EngineFailed>().single.token, _tok(1));
      expect(port.abandoned[Uri.parse(_a)], isTrue);
      expect(mpv.loads, isEmpty);
    },
  );

  test('a failed append of a remote next drops its slot and signal', () async {
    await engine.load(
      _local(1, 'a.flac'),
      next: _remote(2, _b, handoff: 2),
      play: true,
    );
    await _settle();
    expect(port.abandoned[Uri.parse(_b)], isFalse);
    mpv.failAppendOnce = true;
    port.answer(_b);
    await _settle();
    expect(port.abandoned[Uri.parse(_b)], isTrue);
  });

  test('a throw after the next is registered keeps its slot', () async {
    await engine.load(
      _local(1, 'a.flac'),
      next: _remote(2, _b, handoff: 2),
      play: true,
    );
    await _settle();
    mpv
      ..eofOnAppend = true
      ..failPlaylistNextOnce = true;
    port.answer(_b);
    await _settle();
    expect(mpv.loads.where((c) => c[2] == 'append'), hasLength(1));
    expect(mpv.failPlaylistNextOnce, isFalse, reason: 'the throw happened');
    expect(port.abandoned[Uri.parse(_b)], isFalse);
  });

  test('an open that waits too long fails with options-timeout', () async {
    await engine.load(_remote(1, _a), play: true);
    await passGrace();
    clock.advance(_wait);
    await _settle();
    expect(clock.pendingTimers, 0);
    final f = events.whereType<EngineFailed>().single;
    expect(f.code, codeOptionsTimeout);
    expect(port.abandoned[Uri.parse(_a)], isTrue);
    expect(mpv.loads, isEmpty);
  });

  test(
    'a refused entry reaches the failure through _poll with its code',
    () async {
      mpv.duration = null; // it never opens
      await engine.load(_remote(1, _a), play: true);
      await passGrace();
      port.answer(_a);
      await _settle();
      mpv
        ..props['path'] = _a
        ..breakPins = true;
      expect(await engine.runLoadHookForTest(), HookOutcome.refused);
      expect(mpv.props['stream-open-filename'], refusedStreamUrl);
      expect(mpv.commands.where((c) => c.first == 'playlist-clear'), isEmpty);

      // mpv could not open it and went idle.
      events.clear();
      mpv
        ..idle = true
        ..playingPos = -1
        ..ids.clear();
      await engine.poll();
      await pumpEventQueue();
      final f = events.whereType<EngineFailed>().single;
      expect(f.token, _tok(1));
      expect(f.code, codeOptionsNotApplied);
    },
  );

  test('a local failure carries no code', () async {
    mpv.duration = null;
    await engine.load(_local(1, 'a.flac'), play: true);
    mpv
      ..idle = true
      ..playingPos = -1
      ..ids.clear();
    await engine.poll();
    await pumpEventQueue();
    final f = events.whereType<EngineFailed>().single;
    expect(f.code, isNull);
  });

  test('a remote next is appended only after its options arrive', () async {
    await engine.load(
      _local(1, 'a.flac'),
      next: _remote(2, _b, handoff: 2),
      play: true,
    );
    await _settle();
    expect(port.calls, [Uri.parse(_b)], reason: 'resolved at hand-over');
    expect(mpv.loads.where((c) => c[2] == 'append'), isEmpty);
    expect(mpv.ids, [10]);

    port.answer(_b);
    await _settle();
    expect(mpv.loads.where((c) => c[2] == 'append').single[1], _b);
    expect(mpv.ids, [10, 11]);

    // mpv opens it: the slot gives its pins.
    mpv.props['path'] = _b;
    expect(await engine.runLoadHookForTest(), HookOutcome.pinned);
  });

  group('a slotted next', () {
    /// A plays, B is handed in and slotted, mpv then advances to B.
    Future<void> advanceToSlottedB({required bool remoteA}) async {
      await engine.load(
        remoteA ? _remote(1, _a) : _local(1, 'a.flac'),
        next: _remote(2, _b, handoff: 2),
        play: true,
      );
      if (remoteA) {
        await passGrace();
        port.answer(_a);
      }
      await _settle();
      port.answer(_b);
      await _settle();
      expect(mpv.ids, [10, 11]);
      mpv.playingPos = 1;
      await engine.poll();
      await _settle();
    }

    final followUps = <String, Future<void> Function()>{
      'a remote next': () async {
        await engine.setNext(_remote(3, _c, handoff: 3));
      },
      'a local next': () async {
        await engine.setNext(_local(3, 'c.flac', handoff: 3));
      },
      'no next': () => engine.setNext(null),
      'the same track again (repeat one)': () async {
        await engine.setNext(_remote(2, _b, handoff: 4));
      },
    };
    for (final remoteA in [true, false]) {
      for (final f in followUps.entries) {
        test(
          'keeps its signal while playing after a '
          '${remoteA ? 'remote' : 'local'} current, followed by ${f.key}',
          () async {
            await advanceToSlottedB(remoteA: remoteA);
            await f.value();
            await _settle();
            final calls = port.abandonedByCall[Uri.parse(_b)]!;
            expect(calls.first, isFalse);
            await engine.stop();
            await _settle();
            expect(calls.first, isTrue);
          },
        );
      }
    }

    test(
      'is abandoned through its slot when replaced before it plays',
      () async {
        await engine.load(
          _local(1, 'a.flac'),
          next: _remote(2, _b, handoff: 2),
          play: true,
        );
        await _settle();
        port.answer(_b);
        await _settle();
        await engine.setNext(_remote(3, _a, handoff: 3));
        await _settle();
        expect(port.abandoned[Uri.parse(_b)], isTrue);
        expect(port.calls, contains(Uri.parse(_a)));
      },
    );
  });

  test('a replaced next is never appended and is abandoned', () async {
    await engine.load(
      _local(1, 'a.flac'),
      next: _remote(2, _b, handoff: 2),
      play: true,
    );
    await _settle();
    await engine.setNext(_local(3, 'c.flac', handoff: 3));
    await _settle();
    expect(port.abandoned[Uri.parse(_b)], isTrue);
    port.answer(_b);
    await _settle();
    expect(mpv.loads.where((c) => c[1] == _b), isEmpty);
    expect(mpv.ids, hasLength(2));
  });

  test('a local load during a pending remote open wins', () async {
    await engine.load(_remote(1, _a), play: true);
    await passGrace();
    await engine.load(_local(2, 'x.flac'), play: true);
    await _settle();
    expect(port.abandoned[Uri.parse(_a)], isTrue);
    port.answer(_a);
    await _settle();
    expect(mpv.loads.map((c) => c[1]), ['file:///music/x.flac']);
    expect(events.whereType<EngineFailed>(), isEmpty);
  });

  test('stop abandons a waiting open at the call', () async {
    await engine.load(_remote(1, _a), play: true);
    await passGrace();
    await engine.stop();
    await _settle();
    expect(port.abandoned[Uri.parse(_a)], isTrue);
    port.answer(_a);
    await _settle();
    expect(mpv.loads, isEmpty);
  });

  test('a later load of the next URL adopts its resolve', () async {
    await engine.load(
      _local(1, 'a.flac'),
      next: _remote(2, _b, handoff: 2),
      play: true,
    );
    await _settle();
    await engine.setSpeed(1, next: 1.75);
    // mpv has not got it yet; the controller loads the entry itself.
    await engine.load(_remote(2, _b, handoff: 3), play: true);
    expect(port.calls, hasLength(1), reason: 'one port call for the URL');
    port.answer(_b);
    await _settle();
    expect(mpv.loads.where((c) => c[1] == _b).single[2], 'replace');
    mpv.props['path'] = _b;
    expect(await engine.runLoadHookForTest(), HookOutcome.pinned);
    expect(mpv.props[fileSpeed], '1.75');
  });

  test('startup sets the pinned global options', () async {
    await engine.load(_local(1, 'a.flac'), play: false);
    expect(mpv.props['network-timeout'], '45');
    expect(mpv.props['prefetch-playlist'], 'no');
  });

  group('while the command chain is blocked', () {
    Future<Completer<void>> blockChain() async {
      await passGrace();
      final gate = mpv.gate = Completer<void>();
      unawaited(engine.setVolume(10)); // waits on the gate inside the chain
      await _settle();
      return gate;
    }

    test('stop abandons the waiting open at the call', () async {
      await engine.load(_remote(1, _a), play: true);
      final gate = await blockChain();
      unawaited(engine.stop());
      await _settle();
      expect(port.abandoned[Uri.parse(_a)], isTrue);
      gate.complete();
    });

    test('a newer local load abandons it at the call', () async {
      await engine.load(_remote(1, _a), play: true);
      final gate = await blockChain();
      unawaited(engine.load(_local(2, 'x.flac'), play: true));
      await _settle();
      expect(port.abandoned[Uri.parse(_a)], isTrue);
      gate.complete();
    });

    test('dispose abandons it at the call and returns', () async {
      await engine.load(_remote(1, _a), play: true);
      await blockChain();
      await engine.dispose();
      expect(port.abandoned[Uri.parse(_a)], isTrue);
    });
  });

  test('dispose returns when init never completes, with one warning', () async {
    final warnings = <String>[];
    Logger.root.level = Level.ALL;
    final sub = Logger.root.onRecord
        .where((r) => r.level >= Level.WARNING)
        .listen((r) => warnings.add(r.message));
    mpv.gate = Completer<void>(); // the first option set never returns
    unawaited(engine.load(_local(1, 'a.flac'), play: true));
    await _settle();
    await engine.dispose();
    await sub.cancel();
    expect(warnings.where((w) => w.contains('teardown')), hasLength(1));
  });

  test(
    'a load that arrives while a launch starts wins; no slot leaks',
    () async {
      await engine.load(_remote(1, _a), play: true);
      await passGrace();
      final gate = mpv.gate = Completer<void>();
      port.answer(_a);
      await _settle(); // the launch is inside the chain, blocked at `set pause`
      final second = engine.load(_remote(2, _b, handoff: 2), play: true);
      mpv.gate = null;
      gate.complete();
      await second;
      await _settle();
      expect(mpv.loads.where((c) => c[1] == _a), isEmpty);
      expect(port.abandoned[Uri.parse(_a)], isTrue);
      await passGrace();
      port.answer(_b);
      await _settle();
      expect(mpv.loads.map((c) => c[1]), [_b]);
    },
  );

  test('a next that resolves after the end is not put into mpv', () async {
    await engine.load(
      _local(1, 'a.flac'),
      next: _remote(2, _b, handoff: 2),
      play: true,
    );
    await _settle();
    mpv.eofReached = true;
    port.answer(_b);
    await _settle();
    expect(mpv.loads.where((c) => c[2] == 'append'), isEmpty);
    await engine.load(_remote(2, _b, handoff: 3), play: true);
    expect(port.calls, hasLength(1), reason: 'the resolve is adopted');
  });

  for (final replacement in <String, EngineMedia?>{
    'cleared': null,
    'replaced by a local': _local(9, 'z.flac', handoff: 9),
  }.entries) {
    test(
      'a kept pending next that is ${replacement.key} is never appended',
      () async {
        await engine.load(
          _local(1, 'a.flac'),
          next: _remote(2, _b, handoff: 2),
          play: true,
        );
        await _settle();
        // The remote current keeps the pending next (same URL handed again).
        await engine.load(
          _remote(3, _a),
          next: _remote(2, _b, handoff: 3),
          play: true,
        );
        await passGrace();
        await engine.setNext(replacement.value);
        await _settle();
        expect(port.abandoned[Uri.parse(_b)], isTrue);
        port.answer(_a);
        port.answer(_b);
        await _settle();
        expect(mpv.loads.where((c) => c[1] == _b && c[2] == 'append'), isEmpty);
      },
    );
  }

  test('a local load keeps the pending next that is handed again', () async {
    await engine.load(
      _local(1, 'a.flac'),
      next: _remote(2, _b, handoff: 2),
      play: true,
    );
    await _settle();
    await engine.load(
      _local(3, 'c.flac'),
      next: _remote(2, _b, handoff: 3),
      play: true,
    );
    await _settle();
    expect(port.calls, hasLength(1));
    expect(port.abandoned[Uri.parse(_b)], isFalse);
  });

  for (final (name, nextEntry) in [('repeat one', 1), ('queued twice', 2)]) {
    test('$name: a load after a failed open asks the port again', () async {
      // No length: the current one is not open yet.
      mpv.duration = null;
      await engine.load(
        _remote(1, _a),
        next: _remote(nextEntry, _a, handoff: 2),
        play: true,
      );
      await passGrace();
      port.answer(_a);
      await _settle();
      // The next has its answer and is held until the current one opens.
      port.answer(_a);
      await _settle();
      expect(mpv.loads, hasLength(1));
      expect(port.calls, hasLength(2));

      mpv.idle = true;
      engine.pokeForTest();
      await _settle();
      expect(events.whereType<EngineFailed>().single.token, _tok(1));
      expect(port.abandonedByCall[Uri.parse(_a)]!.last, isTrue);

      await engine.load(_remote(1, _a, handoff: 3), play: true);
      await passGrace();
      expect(port.calls, hasLength(3));
    });
  }

  test(
    'after dispose the hook still refuses remote and passes local',
    () async {
      await engine.dispose();
      mpv.props['path'] = _a;
      expect(await engine.runLoadHookForTest(), HookOutcome.refused);
      expect(mpv.props['stream-open-filename'], refusedStreamUrl);
      mpv.props['path'] = '/music/a.flac';
      expect(await engine.runLoadHookForTest(), HookOutcome.local);
    },
  );
}
