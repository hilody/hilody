import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/play_log_writer.dart';
import 'package:hilody/src/playback/data/start_guard.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_commands.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/queue_logic.dart';
import 'package:hilody/src/playback/domain/replaced_queue.dart';
import 'package:hilody/src/playback/state/listen_recorder.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _live = RemoteSourceEntry(
  name: 'Audius',
  live: true,
  account: null,
  locked: false,
);

/// The source state the guard sees: install `inst-1` is gone.
StartSources _removed() => StartSources(
  sources: RemoteSources({
    'inst-1': const RemoteSourceEntry(
      name: 'Audius',
      live: false,
      account: null,
      locked: false,
    ),
  }),
  locked: const {},
);

void main() {
  late Harness h;
  late FakeRemotePlayback remote;
  var sources = _removed;
  var guardCalls = 0;
  var sourceCalls = 0;

  /// Rows 0-5 are online (inst-1), rows 6-11 are files.
  Future<void> start({
    int remoteTracks = 6,
    StartGuard Function(Harness h)? guard,
    bool withoutGuard = false,
    ListenRecorder Function(Harness h)? makeListens,
  }) async {
    remote = FakeRemotePlayback()..removed.add('inst-1');
    h = await Harness.create(
      tracks: 6,
      remoteTracks: remoteTracks,
      remote: remote,
      makeListens: makeListens,
      startGuard: withoutGuard
          ? null
          : guard ??
                (h) => (tracks, startIndex) {
                  guardCalls++;
                  return checkStart(
                    tracks: tracks,
                    startIndex: startIndex,
                    loadRows: (ids) => loadStartRows(h.db, ids),
                    sources: () async {
                      sourceCalls++;
                      return sources();
                    },
                  );
                },
    );
  }

  setUp(() {
    sources = _removed;
    guardCalls = 0;
    sourceCalls = 0;
  });
  tearDown(() => h.close());

  List<TrackId> online([int n = 3]) => h.tracks.sublist(0, n);
  List<TrackId> files([int n = 3]) {
    final first = h.tracks.length - 6;
    return h.tracks.sublist(first, first + n);
  }

  /// Plays two files and gets the engine going, as a running session.
  Future<void> running() async {
    await h.c.playTracks(files(), startIndex: 1, context: ctx);
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
    await h.settle();
    h.engine.commands.clear();
  }

  group('a refused play changes nothing', () {
    test('queue, position, intent, shuffle, repeat and undo stay', () async {
      await start();
      await running();
      await h.c.setShuffle(true);
      await h.c.setRepeat(RepeatMode.all);
      final removed = await h.c.remove({h.c.queueState.items.last.entryId});
      await h.settle();
      expect(removed, isNotNull);
      final before = h.c.queueState;
      final context = h.c.context;
      final events = <Object>[];
      final subs = [
        h.c.nowPlaying.listen(events.add),
        h.c.queueView.listen(events.add),
        h.c.transport.listen(events.add),
        h.c.position.listen(events.add),
      ];
      final replaced = <ReplacedQueue>[];
      subs.add(h.c.queueReplaced.listen(replaced.add));
      await h.settle();
      final seen = events.length;
      h.notices.clear();
      h.engine.commands.clear();

      final started = await h.c.playTracks(
        online(),
        startIndex: 1,
        shuffle: true,
        context: ctx,
      );
      await h.settle();

      expect(started, isFalse);
      expect(h.c.queueState.items, before.items);
      expect(h.c.queueState.current, before.current);
      expect(h.c.queueState.shuffled, isTrue);
      expect(h.c.queueState.repeat, RepeatMode.all);
      expect(h.c.intent, PlayIntent.playing);
      expect(h.c.context, context);
      expect(events.length, seen, reason: 'nothing was published');
      expect(replaced, isEmpty);
      expect(h.engine.commands, isEmpty);
      for (final s in subs) {
        await s.cancel();
      }
      // The undo of the earlier removal is still on offer.
      await h.c.undo(removed!);
      await h.settle();
      expect(h.c.queueState.items.length, before.items.length + 1);
    });

    test('says why once, naming the song at the start index', () async {
      await start();
      await h.c.playTracks(online(3), startIndex: 2, context: ctx);
      await h.settle();
      expect(h.notices, hasLength(1));
      final notice = h.notices.single as TrackSkipped;
      expect(notice.title, 'Levitating');
      expect(notice.reason, UnplayableReason.sourceRemoved);
      expect(notice.count, 3);
    });

    test('a locked source gives the Pro reason', () async {
      sources = () => StartSources(
        sources: RemoteSources({'inst-1': _live}),
        locked: const {'inst-1'},
      );
      await start();
      await h.c.playTracks(online(2), context: ctx);
      final notice = h.notices.single as TrackSkipped;
      expect(notice.reason, UnplayableReason.proLocked);
      expect(notice.count, 2);
    });

    test('an empty queue stays empty', () async {
      await start();
      expect(await h.c.playTracks(online(), context: ctx), isFalse);
      await h.settle();
      expect(h.c.queueState.items, isEmpty);
      expect(h.engine.loads, isEmpty);
    });

    test('empty-queue enqueue and playNext refuse locked online lists without publishing or reconciling', () async {
      sources = () => StartSources(
        sources: RemoteSources({'inst-1': _live}),
        locked: const {'inst-1'},
      );
      late SpyListenRecorder spyListens;
      await start(
        makeListens: (h) => spyListens = SpyListenRecorder(
          writer: PlayLogWriter(h.db),
          deviceId: () => 'test-device',
          wallClock: () => h.now,
          monotonic: () => h.mono,
        ),
      );
      await h.settle();
      final beforeObserve = spyListens.observeCalls;

      await h.c.enqueue(online(2));
      await h.settle();
      expect(h.c.queueState.items, isEmpty);
      expect(h.engine.loads, isEmpty);
      expect(h.notices, hasLength(1));
      expect(
        (h.notices.single as TrackSkipped).reason,
        UnplayableReason.proLocked,
      );
      expect((h.notices.single as TrackSkipped).count, 2);
      expect(
        spyListens.observeCalls,
        beforeObserve,
        reason: 'refused enqueue does not publish',
      );

      h.notices.clear();
      await h.c.playNext(online(3));
      await h.settle();
      expect(h.c.queueState.items, isEmpty);
      expect(h.engine.loads, isEmpty);
      expect(h.notices, hasLength(1));
      expect(
        (h.notices.single as TrackSkipped).reason,
        UnplayableReason.proLocked,
      );
      expect((h.notices.single as TrackSkipped).count, 3);
      expect(
        spyListens.observeCalls,
        beforeObserve,
        reason: 'refused playNext does not publish',
      );

      // On an empty queue with an existing engine, a refused start must not
      // mark the controller dirty or trigger a reconcile halt.
      await running();
      await h.c.clearQueue();
      await h.settle();
      h.notices.clear();
      h.engine.commands.clear();
      final deactivationsBefore = h.focus.deactivations;
      final observeAfterClear = spyListens.observeCalls;

      await h.c.enqueue(online(2));
      await h.settle();
      expect(h.c.queueState.items, isEmpty);
      expect(
        h.engine.commands,
        isEmpty,
        reason: 'refused enqueue does not reconcile or halt the engine',
      );
      expect(h.focus.deactivations, deactivationsBefore);
      expect(spyListens.observeCalls, observeAfterClear);

      h.notices.clear();
      await h.c.playNext(online(3));
      await h.settle();
      expect(h.c.queueState.items, isEmpty);
      expect(
        h.engine.commands,
        isEmpty,
        reason: 'refused playNext does not reconcile or halt the engine',
      );
      expect(h.focus.deactivations, deactivationsBefore);
      expect(spyListens.observeCalls, observeAfterClear);
    });

    test(
      'non-empty queue enqueue and playNext bypass the start guard',
      () async {
        await start();
        await running();
        h.notices.clear();
        final before = h.c.queueState.items.length;

        await h.c.enqueue(online(1));
        await h.c.playNext(online(1));
        await h.settle();
        expect(h.c.queueState.items, hasLength(before + 2));
        expect(h.notices.whereType<TrackSkipped>(), isEmpty);
      },
    );

    test('a running sleep fade goes on, an accepted play ends it', () async {
      await start();
      await running();
      await h.c.fadeOutForSleep(const Duration(seconds: 10));
      expect(h.ticker.active, 1);
      h.engine.commands.clear();

      await h.c.playTracks(online(), context: ctx);
      await h.settle();
      expect(h.ticker.active, 1, reason: 'the fade survived the refusal');
      h.now += 5000;
      h.ticker.fire();
      await h.settle();
      expect(h.engine.commands, ['volume:50']);

      await h.c.playTracks(files(), context: ctx);
      await h.settle();
      expect(h.ticker.active, 0, reason: 'an accepted play ends the fade');
    });

    test('two quick plays keep their order', () async {
      await start();
      await running();
      // The refused one comes first and must not overtake the accepted one.
      final refused = h.c.playTracks(online(), context: ctx);
      final accepted = h.c.playTracks(files(2), startIndex: 1, context: ctx);
      final refusedAgain = h.c.playTracks(online(2), context: ctx);
      expect(await refused, isFalse);
      expect(await accepted, isTrue);
      expect(await refusedAgain, isFalse);
      await h.settle();
      expect(h.c.queueState.items.map((i) => i.trackId), files(2));
      expect(h.notices.whereType<TrackSkipped>(), hasLength(2));
    });
  });

  group('let through', () {
    test('a mixed list plays and the player skips what cannot play', () async {
      await start();
      expect(
        await h.c.playTracks(
          [...online(2), files().first],
          startIndex: 2,
          context: ctx,
        ),
        isTrue,
      );
      await h.settle();
      expect(h.c.queueState.items, hasLength(3));
      expect(h.c.queueState.current, 2);
    });

    test('a list of files never asks for the sources', () async {
      await start();
      await h.c.playTracks(files(), context: ctx);
      expect(guardCalls, 1);
      expect(sourceCalls, 0);
      expect(h.c.queueState.items, hasLength(3));
    });

    test('without a guard every play goes through', () async {
      await start(withoutGuard: true);
      expect(await h.c.playTracks(online(), context: ctx), isTrue);
      expect(h.c.queueState.items, hasLength(3));
    });

    test('a guard that throws lets the play through', () async {
      await start(
        guard: (_) =>
            (_, _) => throw StateError('boom'),
      );
      expect(await h.c.playTracks(online(), context: ctx), isTrue);
      expect(h.c.queueState.items, hasLength(3));
    });

    test('a read that fails in the database lets the play through', () async {
      await start(
        guard: (_) =>
            (tracks, index) => checkStart(
              tracks: tracks,
              startIndex: index,
              loadRows: (_) => throw StateError('db'),
              sources: () async => sources(),
            ),
      );
      expect(await h.c.playTracks(online(), context: ctx), isTrue);
    });

    test('sources that never loaded let the play through', () async {
      await start(
        guard: (h) =>
            (tracks, index) => checkStart(
              tracks: tracks,
              startIndex: index,
              loadRows: (ids) => loadStartRows(h.db, ids),
              sources: () async => null,
            ),
      );
      expect(await h.c.playTracks(online(), context: ctx), isTrue);
    });

    test('60 blocked songs between two good ones', () async {
      await start(remoteTracks: 60);
      final ids = [h.tracks[60], ...h.tracks.sublist(0, 60), h.tracks[61]];
      expect(await h.c.playTracks(ids, context: ctx), isTrue);
      await h.settle();
      expect(h.c.queueState.items, hasLength(62));
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
      await h.settle();
      // Next passes all of them, with one notice, to the last good song.
      h.notices.clear();
      await h.c.next();
      await h.settle();
      expect(h.c.queueState.current, 61);
      expect(h.notices.whereType<TrackSkipped>(), hasLength(1));
      expect((h.notices.single as TrackSkipped).count, 60);
    });
  });

  group('a controller closed while the guard waits', () {
    late Completer<void> wait;

    Future<void> startWaiting() async {
      wait = Completer<void>();
      await start(
        guard: (_) => (tracks, index) async {
          await wait.future;
          return null;
        },
      );
    }

    test('replaces nothing, says nothing', () async {
      await startWaiting();
      final play = h.c.playTracks(online(), context: ctx);
      await Future<void>.delayed(Duration.zero);
      // The close waits for the running play, which waits for the guard.
      final closing = h.c.dispose();
      wait.complete();
      await closing;
      expect(await play, isFalse);
      expect(h.c.queueState.items, isEmpty);
      expect(h.notices, isEmpty);
    });

    test('the tool play throws and replaces nothing', () async {
      await startWaiting();
      final play = h.c.playTracksForTool(online(), contextLabel: 'chat');
      final failed = expectLater(play, throwsA(isA<AllTracksUnplayable>()));
      await Future<void>.delayed(Duration.zero);
      // The close waits for the running play, which waits for the guard.
      final closing = h.c.dispose();
      wait.complete();
      await closing;
      await failed;
      expect(h.c.queueState.items, isEmpty);
      expect(h.notices, isEmpty);
    });
  });

  group('playTracksForTool', () {
    test('throws without changing the queue, with one notice', () async {
      await start();
      await running();
      final before = h.c.queueState.items;
      h.notices.clear();
      await expectLater(
        h.c.playTracksForTool(online(), contextLabel: 'chat'),
        throwsA(isA<AllTracksUnplayable>()),
      );
      await h.settle();
      expect(h.c.queueState.items, before);
      expect(h.notices.whereType<TrackSkipped>(), hasLength(1));
    });

    test('plays a list the guard accepts', () async {
      await start();
      final result = await h.c.playTracksForTool(files(), contextLabel: 'chat');
      expect(result.previous, isNull);
      expect(h.c.queueState.items, hasLength(3));
    });
  });

  test('the guard runs inside the chain, one play at a time', () async {
    final gate = Completer<void>();
    var running = 0;
    var overlap = false;
    await start(
      guard: (_) => (tracks, index) async {
        running++;
        overlap = overlap || running > 1;
        await gate.future;
        running--;
        return null;
      },
    );
    final a = h.c.playTracks(files(1), context: ctx);
    final b = h.c.playTracks(files(2), context: ctx);
    await Future<void>.delayed(Duration.zero);
    expect(running, 1);
    gate.complete();
    await Future.wait([a, b]);
    expect(overlap, isFalse);
    expect(h.c.queueState.items, hasLength(2), reason: 'the later play won');
  });
}
