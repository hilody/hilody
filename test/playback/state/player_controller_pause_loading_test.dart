import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_loading.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _show = Duration(milliseconds: 500);
const _slow = Duration(seconds: 10);
const _s200 = Duration(seconds: 200);

void main() {
  late Harness h;
  late List<PlaybackLoading> seen;
  late List<PlaybackPosition> positions;

  PlaybackLoading now() => seen.last;
  int entry(int i) => h.c.queueState.items[i].entryId;

  Future<void> make({int remote = 3, int? ms = 200000, int tracks = 0}) async {
    h = await Harness.create(
      tracks: tracks,
      remoteTracks: remote,
      remoteDurationMs: ms,
      remote: FakeRemotePlayback(),
    );
    addTearDown(h.close);
    seen = [];
    positions = [];
    h.c.loading.listen(seen.add);
    h.c.position.listen(positions.add);
  }

  Future<void> pump() => h.settle();

  Future<void> fire(Duration length) async {
    h.loadingTicker.fireFor(length);
    await pump();
  }

  Future<void> sound(bool on) async {
    h.engine.setSounding(on);
    await pump();
  }

  /// Engine commands without the volume calls.
  List<String> commands() =>
      h.engine.commands.where((c) => !c.startsWith('volume')).toList();

  int count(String command) => commands().where((c) => c == command).length;

  /// Plays from the first entry with a slow first byte and shows the ring.
  Future<void> openShown() async {
    h.engine.holdSound = true;
    await h.play();
    await pump();
    await fire(_show);
    expect(now().kind, LoadingKind.opening);
  }

  /// Plays with sound, the file open, and the position at [at].
  Future<void> playingAt(Duration at, {Duration length = _s200}) async {
    await h.play();
    await pump();
    h.engine.emit(EngineLoaded(h.loadedToken, length));
    await pump();
    h.engine.tickPosition(at);
    await pump();
  }

  /// Data stops and 0.5 s pass: stalled, shown.
  Future<void> stallShown() async {
    await sound(false);
    await fire(_show);
    expect(now(), isA<PlaybackLoading>());
    expect(now().kind, LoadingKind.stalled);
  }

  /// Position ticks every [step] seconds with the recorder's clock moving
  /// the same, from [from] up to and including [to].
  Future<void> ticks(int from, int to, {int step = 5}) async {
    for (var s = from + step; s <= to; s += step) {
      h.mono += Duration(seconds: step);
      h.engine.tickPosition(Duration(seconds: s));
      await pump();
    }
  }

  Future<List<({int track, int ms})>> listens() async {
    await h.c.flushListens();
    final rows = await h.db
        .customSelect('SELECT track_id, listened_ms FROM play_log ORDER BY id')
        .get();
    return [
      for (final r in rows)
        (track: r.read<int>('track_id'), ms: r.read<int>('listened_ms')),
    ];
  }

  group('pause while loading', () {
    test(
      'at 1 s of an open: engine stopped, focus kept, Play reloads',
      () async {
        await make();
        await openShown();
        final old = h.loadedToken;
        await h.c.pause();
        await pump();

        expect(commands(), ['load', 'stop']);
        expect(h.focus.deactivations, 0);
        expect(h.c.intent, PlayIntent.paused);
        expect(now().kind, LoadingKind.none);
        expect(positions.last.position, Duration.zero);
        expect(positions.last.duration, const Duration(milliseconds: 200000));

        // The old load answers late: nothing happens, nothing sounds.
        h.engine.emit(EngineLoaded(old, _s200));
        h.engine.tickPosition(const Duration(seconds: 3));
        await pump();
        expect(commands(), ['load', 'stop']);
        expect(now().kind, LoadingKind.none);

        h.engine.holdSound = false;
        await h.c.play();
        await pump();
        expect(h.engine.loads, hasLength(2));
        expect(h.loadedToken, isNot(old));
        expect(h.engine.lastStart, Duration.zero);
        expect(h.engine.lastLoadPlay, isTrue);
        expect(h.focus.deactivations, 0);
      },
    );

    test(
      'in a stall at 100 s: position and length kept, Play resumes there',
      () async {
        await make();
        await playingAt(const Duration(seconds: 100));
        await stallShown();
        await h.c.pause();
        await pump();

        expect(commands(), ['load', 'stop']);
        expect(h.focus.deactivations, 0);
        expect(positions.last.position, const Duration(seconds: 100));
        expect(positions.last.duration, const Duration(milliseconds: 200000));
        expect(positions.last.seekable, isTrue);

        await h.c.play();
        await pump();
        expect(h.engine.loads, hasLength(2));
        expect(h.engine.lastStart, const Duration(seconds: 100));
      },
    );

    test(
      'a local file and a stall younger than 0.5 s pause as usual',
      () async {
        await make(remote: 0, tracks: 3);
        await openShown();
        await h.c.pause();
        await pump();
        expect(count('stop'), 0);
        expect(count('pause'), 1);

        await make();
        await playingAt(const Duration(seconds: 30));
        await sound(false);
        expect(now().kind, LoadingKind.none);
        await h.c.pause();
        await pump();
        expect(count('stop'), 0);
        expect(count('pause'), 1);
      },
    );

    test('in a stall the engine length wins over the row length', () async {
      await make(ms: 180000);
      await playingAt(const Duration(seconds: 100));
      await stallShown();
      await h.c.pause();
      await pump();
      expect(count('stop'), 1);
      expect(positions.last.duration, _s200);
    });

    test(
      'a pause inside the idle window of a gapless change is an ordinary pause',
      () async {
        await make();
        await playingAt(const Duration(seconds: 100));
        final next = h.engine.nexts.where((n) => n != null).last!.token;
        await sound(false);
        h.engine.emit(EngineAdvanced(next));
        await pump();
        expect(now().kind, LoadingKind.none);
        await h.c.pause();
        await pump();
        expect(count('stop'), 0);
        expect(h.c.intent, PlayIntent.paused);
        expect(h.c.queueState.current, 1);
      },
    );

    test('burst: Pause + Play is one load and no stop', () async {
      await make();
      await openShown();
      await Future.wait([h.c.pause(), h.c.play()]);
      await pump();
      expect(h.engine.loads, hasLength(1));
      expect(count('stop'), 0);
      expect(count('pause'), 0);
      expect(h.c.intent, PlayIntent.playing);
    });

    test('burst: Pause + Next holds the next entry, one stop', () async {
      await make();
      await openShown();
      await Future.wait([h.c.pause(), h.c.next()]);
      await pump();
      expect(count('stop'), 1);
      expect(h.engine.loads, hasLength(1));
      expect(h.c.queueState.currentItem!.entryId, entry(1));
      expect(h.c.intent, PlayIntent.paused);
      expect(now().kind, LoadingKind.none);
    });

    test('burst: Pause + Play + Pause is stopped', () async {
      await make();
      await openShown();
      await Future.wait([h.c.pause(), h.c.play(), h.c.pause()]);
      await pump();
      expect(count('stop'), 1);
      expect(h.engine.loads, hasLength(1));
      expect(h.c.intent, PlayIntent.paused);
    });

    test('late events of the stopped load change nothing', () async {
      await make();
      await openShown();
      final old = h.loadedToken;
      await h.c.pause();
      await pump();

      h.engine.emit(EngineFailed(old, 'open failed', code: 'boom'));
      h.engine.emit(
        EngineAdvanced(
          EngineToken(
            entryId: entry(1),
            generation: old.generation,
            handoff: old.handoff + 1,
          ),
        ),
      );
      h.engine.emit(EngineLoaded(old, _s200));
      await pump();

      expect(h.notices, isEmpty);
      expect(h.c.queueState.current, 0);
      expect(h.c.intent, PlayIntent.paused);
      expect(h.engine.loads, hasLength(1));

      // Not marked bad: Play opens the same entry again.
      await h.c.play();
      await pump();
      expect(h.engine.loads, hasLength(2));
      expect(h.c.queueState.current, 0);
      expect(h.notices, isEmpty);
    });

    test('a one-song queue stays paused after a late failure', () async {
      await make(remote: 1);
      await openShown();
      final old = h.loadedToken;
      await h.c.pause();
      await pump();
      h.engine.emit(EngineFailed(old, 'open failed'));
      h.engine.emit(
        EngineAdvanced(
          EngineToken(
            entryId: entry(0),
            generation: old.generation,
            handoff: old.handoff + 1,
          ),
        ),
      );
      await pump();
      expect(h.c.intent, PlayIntent.paused);
      expect(h.c.queueState.current, 0);
      expect(h.notices.whereType<QueueEnd>(), isEmpty);
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(now().kind, LoadingKind.none);
    });

    test('an interruption in a load, then its end, loads again', () async {
      await make();
      await openShown();
      await h.c.pause();
      await pump();
      expect(h.focus.deactivations, 0);
      h.engine.holdSound = false;
      await h.c.play();
      await pump();
      expect(h.engine.loads, hasLength(2));
      expect(h.c.intent, PlayIntent.playing);
      expect(now().kind, LoadingKind.none);
    });

    test('stop after pausing a shown load releases kept focus', () async {
      await make();
      await openShown();
      await h.c.pause();
      await pump();
      expect(h.focus.deactivations, 0);

      await h.c.stop();
      await pump();
      expect(h.c.intent, PlayIntent.stopped);
      expect(h.focus.deactivations, 1);
    });

    test('play after pausing a shown load releases kept focus when all entries are unplayable', () async {
      await make(remote: 2);
      await openShown();
      await h.c.pause();
      await pump();
      expect(h.focus.deactivations, 0);

      for (final id in h.tracks) {
        await h.markMissing(id);
      }
      await h.c.play();
      await pump();
      expect(h.notices.whereType<StoppedAtFailure>(), hasLength(1));
      expect(h.notices.whereType<QueueEnd>(), isEmpty);
      expect(h.c.intent, PlayIntent.paused);
      expect(h.focus.deactivations, 1);
    });
  });

  group('seek while opening', () {
    test('seek and seekRelative do nothing; Previous restarts', () async {
      await make();
      await openShown();
      await h.c.seek(const Duration(seconds: 30));
      await h.c.seekRelative(const Duration(seconds: 10));
      expect(commands().where((c) => c.startsWith('seek')), isEmpty);
      expect(positions.last.position, Duration.zero);

      await h.c.previous();
      await pump();
      expect(commands(), contains('seek:0'));
    });

    test('once the file is open a seek works', () async {
      await make();
      await openShown();
      h.engine.emit(EngineLoaded(h.loadedToken, _s200));
      await pump();
      await h.c.seek(const Duration(seconds: 30));
      expect(commands(), contains('seek:30000'));
    });
  });

  group('listens', () {
    Future<int> listenedWith({required bool stall}) async {
      await make(remote: 1);
      await playingAt(Duration.zero);
      await ticks(0, 60);
      if (stall) {
        await sound(false);
        h.mono += _slow;
        await fire(_show);
        await fire(_slow);
        await sound(true);
      }
      await ticks(60, 120);
      final rows = await listens();
      expect(rows, hasLength(1));
      return rows.single.ms;
    }

    test('a 10 s stall counts the same as none', () async {
      final plain = await listenedWith(stall: false);
      final stalled = await listenedWith(stall: true);
      expect(stalled, plain);
      expect(plain, 120000);
    });

    test('a 12 min song, stall and pause at 5:00, played to the end: one '
        'listen with the whole time', () async {
      await make(remote: 1, ms: 720000);
      const length = Duration(minutes: 12);
      await playingAt(Duration.zero, length: length);
      await ticks(0, 300);
      await stallShown();
      await h.c.pause();
      await pump();
      expect(count('stop'), 1);

      var rows = await listens();
      expect(rows, hasLength(1));
      expect(rows.single.ms, 300000);

      await h.c.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, length));
      await pump();
      await ticks(300, 720);
      h.engine.emit(EngineEnded(h.loadedToken));
      await pump();

      rows = await listens();
      expect(rows, hasLength(1));
      expect(rows.single.ms, 720000);
    });

    for (final (speed, own) in [
      (0.5, false),
      (1.0, false),
      (2.0, false),
      (2.0, true),
    ]) {
      test('the listen kept after a stopped load counts song time at '
          '$speed× (own: $own)', () async {
        await make(remote: 1);
        if (!own) await h.c.setSpeed(speed);
        await playingAt(Duration.zero);
        if (own) {
          await h.c.setSongSpeed(h.tracks.first, on: true);
          await h.c.setSpeed(speed);
        }
        // A tick every 4 s of clock, beyond the seek slack at 2×.
        Future<void> hear(int from, int to) async {
          for (var at = from + 4 * speed; at <= to; at += 4 * speed) {
            h.mono += const Duration(seconds: 4);
            h.engine.tickPosition(Duration(milliseconds: (at * 1000).round()));
            await pump();
          }
        }

        await hear(0, 40);
        await stallShown();
        await h.c.pause();
        await pump();
        expect(count('stop'), 1);
        h.mono += const Duration(minutes: 5);
        await h.c.play();
        await pump();
        h.engine.emit(EngineLoaded(h.loadedToken, _s200));
        await pump();
        expect(h.engine.loads.last.speed, speed);
        await hear(40, 120);
        final rows = await listens();
        expect(rows, hasLength(1));
        expect(rows.single.ms, 120000);
      });
    }

    test('two parts too short alone count together', () async {
      await make(remote: 1);
      await playingAt(Duration.zero);
      await ticks(0, 60);
      await stallShown();
      await h.c.pause();
      await pump();
      expect(await listens(), isEmpty);

      await h.c.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, _s200));
      await pump();
      await ticks(60, 120);
      final rows = await listens();
      expect(rows, hasLength(1));
      expect(rows.single.ms, 120000);
    });

    test('pause in a stall, then Next: the listen ends there', () async {
      await make(remote: 2);
      await playingAt(Duration.zero);
      await ticks(0, 120);
      await stallShown();
      await h.c.pause();
      await h.c.next();
      await pump();
      await h.c.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, _s200));
      await pump();
      await ticks(0, 120);

      final rows = await listens();
      expect(rows, hasLength(2));
      expect(rows[0].track, isNot(rows[1].track));
      expect(rows[0].ms, 120000);
      expect(rows[1].ms, 120000);
    });
  });
}
