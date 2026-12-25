import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_loading.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _show = Duration(milliseconds: 500);
const _slow = Duration(seconds: 10);

Matcher _is(LoadingKind kind, {bool shown = false}) => isA<PlaybackLoading>()
    .having((l) => l.kind, 'kind', kind)
    .having((l) => l.shown, 'shown', shown);

void main() {
  late Harness h;
  late List<PlaybackLoading> seen;
  late List<PlaybackPosition> positions;

  PlaybackLoading now() => seen.last;
  int entry([int? i]) => i == null
      ? h.c.queueState.currentItem!.entryId
      : h.c.queueState.items[i].entryId;
  EngineToken nextToken() => h.engine.nexts.where((n) => n != null).last!.token;

  Future<void> make({
    int tracks = 4,
    int remote = 0,
    int? remoteDurationMs = 200000,
    Future<void> Function(Harness h)? prepare,
  }) async {
    h = await Harness.create(
      tracks: tracks,
      remoteTracks: remote,
      remoteDurationMs: remoteDurationMs,
      remote: remote > 0 ? FakeRemotePlayback() : null,
      prepare: prepare,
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

  /// Plays from the first entry with the engine silent (a slow first byte),
  /// and shows the ring.
  Future<void> openShown({bool asked = true}) async {
    h.engine.holdSound = true;
    await (asked ? h.play() : h.playUnasked());
    await pump();
    await fire(_show);
  }

  group('opening', () {
    test('Play: opening at once, shown after 0.5 s of silence', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      expect(now(), _is(LoadingKind.opening));
      expect(now().entryId, entry());
      expect(h.loadingTicker.made.map((t) => t.length), [_show, _slow]);
      await fire(_show);
      expect(now(), _is(LoadingKind.opening, shown: true));
    });

    test('sound before 0.5 s never shows; the clocks stop', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await sound(true);
      expect(now(), _is(LoadingKind.none));
      expect(seen.any((l) => l.shown), isFalse);
      expect(h.loadingTicker.made.every((t) => t.cancelled), isTrue);
    });

    test('a timer of an older silence does nothing', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await sound(true);
      h.loadingTicker.fireCancelled();
      await pump();
      expect(now(), _is(LoadingKind.none));
      expect(seen.any((l) => l.shown), isFalse);
    });

    test('EngineLoaded without sound: stalled, shown is kept', () async {
      await make();
      await openShown();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      expect(now(), _is(LoadingKind.stalled, shown: true));
    });

    test('EngineLoaded before 0.5 s: stalled, not shown yet', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      expect(now(), _is(LoadingKind.stalled));
      await fire(_show);
      expect(now(), _is(LoadingKind.stalled, shown: true));
    });

    test('sound ends opening and stalled at once', () async {
      await make();
      await openShown();
      await sound(true);
      expect(now(), _is(LoadingKind.none));
      expect(h.loadingTicker.made.every((t) => t.cancelled), isTrue);
    });

    test(
      'Next while shown: the new entry stays shown, slow clock restarts',
      () async {
        await make();
        await openShown();
        final first = entry();
        await h.c.next();
        await pump();
        expect(now(), _is(LoadingKind.opening, shown: true));
        expect(now().entryId, isNot(first));
        expect(now().entryId, entry());
        final made = h.loadingTicker.made;
        expect(made.where((t) => t.length == _show), hasLength(1));
        final slow = made.where((t) => t.length == _slow).toList();
        expect(slow, hasLength(2));
        expect(slow.first.cancelled, isTrue);
        expect(slow.last.cancelled, isFalse);
      },
    );

    test('Next before it is shown keeps one silence', () async {
      await make();
      h.engine.holdSound = true;
      await h.play(start: 2);
      await pump();
      await h.c.next();
      await pump();
      expect(now(), _is(LoadingKind.opening));
      expect(
        h.loadingTicker.made.where((t) => t.length == _show),
        hasLength(1),
      );
    });

    test(
      'a failed track is skipped: opening of the next, still shown',
      () async {
        await make();
        await openShown(asked: false);
        h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
        await pump();
        expect(now(), _is(LoadingKind.opening, shown: true));
        expect(now().entryId, entry(1));
      },
    );

    test('the preloaded next is never part of the state', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      h.engine.emit(EngineLoaded(nextToken(), const Duration(seconds: 100)));
      await pump();
      expect(now(), _is(LoadingKind.opening));
      expect(now().entryId, entry(0));
      expect(
        seen.every((l) => l.entryId == null || l.entryId == entry(0)),
        isTrue,
      );
    });
  });

  group('while playing', () {
    Future<void> playing({int tracks = 4}) async {
      await make(tracks: tracks);
      await h.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      expect(now(), _is(LoadingKind.none));
    }

    test(
      'gapless change: none; 0.5 s of silence afterwards shows it',
      () async {
        await playing();
        h.engine.emit(EngineAdvanced(nextToken()));
        await pump();
        expect(now(), _is(LoadingKind.none));
        await sound(false);
        expect(now(), _is(LoadingKind.none));
        await fire(_show);
        expect(now(), _is(LoadingKind.opening, shown: true));
        expect(now().entryId, entry(1));
        await sound(true);
        expect(now(), _is(LoadingKind.none));
      },
    );

    test('repeat one: the same entry again says nothing at first', () async {
      await make();
      await h.c.setRepeat(RepeatMode.one);
      await h.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      h.engine.emit(EngineAdvanced(nextToken()));
      await pump();
      await sound(false);
      expect(now(), _is(LoadingKind.none));
      await fire(_show);
      expect(now().kind, isNot(LoadingKind.none));
      expect(now().shown, isTrue);
      expect(now().entryId, entry(0));
    });

    test(
      'data runs out in mid-song: none for 0.5 s, then stalled shown',
      () async {
        await playing();
        await sound(false);
        expect(now(), _is(LoadingKind.none));
        await fire(_show);
        expect(now(), _is(LoadingKind.stalled, shown: true));
        await sound(true);
        expect(now(), _is(LoadingKind.none));
      },
    );

    test('a stall that heals before 0.5 s never leaves none', () async {
      await playing();
      seen.clear();
      await sound(false);
      await sound(true);
      expect(seen.every((l) => l.kind == LoadingKind.none), isTrue);
    });

    test(
      '50 gapless changes with 40 ms and 270 ms of silence stay none',
      () async {
        await playing(tracks: 60);
        seen.clear();
        for (var i = 0; i < 50; i++) {
          final next = nextToken();
          h.engine.emit(EngineAdvanced(next));
          await pump();
          h.engine.emit(EngineLoaded(next, const Duration(seconds: 200)));
          await pump();
          await sound(false);
          // Odd rounds: the longer silence measured on the phone (about
          // 270 ms); the 0.5 s timer is never due in either.
          if (i.isOdd) await pump();
          await sound(true);
        }
        expect(seen.where((l) => l.kind != LoadingKind.none), isEmpty);
        expect(h.c.queueState.current, 50);
      },
    );

    test('gapless change in the phone order (idle first, then the move) stays none', () async {
      await playing(tracks: 60);
      seen.clear();
      positions.clear();
      for (var i = 0; i < 50; i++) {
        final next = nextToken();
        await sound(false);
        // Silence of 145 ms and 270 ms: the move comes 100-120 ms in.
        h.engine.emit(EngineAdvanced(next));
        await pump();
        if (i.isOdd) {
          h.engine.emit(EngineLoaded(next, const Duration(seconds: 200)));
          await pump();
        }
        await sound(true);
      }
      expect(seen.where((l) => l.kind != LoadingKind.none), isEmpty);
      expect(positions.where((p) => !p.seekable), isEmpty);
      expect(h.c.queueState.current, 50);
    });

    test('phone order then silence past 0.5 s shows the new entry', () async {
      await make();
      await h.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      await sound(false);
      h.engine.emit(EngineAdvanced(nextToken()));
      await pump();
      expect(seen.last, _is(LoadingKind.none));
      await fire(_show);
      expect(now(), _is(LoadingKind.opening, shown: true));
      expect(now().entryId, entry(1));
    });

    test(
      'a promote shows the entry\'s own row length, not the old file\'s',
      () async {
        await make(remote: 3, remoteDurationMs: 180000);
        await h.play();
        await pump();
        h.engine.emit(
          EngineLoaded(h.loadedToken, const Duration(seconds: 200)),
        );
        await pump();
        final old = h.loadedToken;
        // The engine moves to the next entry with a hand-over the player did
        // not make: the length it handed belongs to nothing here.
        h.engine.emit(
          EngineAdvanced(
            EngineToken(
              entryId: entry(1),
              generation: old.generation,
              handoff: old.handoff + 50,
            ),
          ),
        );
        await pump();
        expect(h.c.queueState.current, 1);
        expect(positions.last.entryId, entry(1));
        expect(positions.last.duration, const Duration(seconds: 180));
      },
    );

    test(
      'paused open file, then Play: nothing shows for a local song',
      () async {
        await playing();
        await h.c.pause();
        await pump();
        expect(now(), _is(LoadingKind.none));
        seen.clear();
        await h.c.play();
        await pump();
        expect(seen.where((l) => l.kind != LoadingKind.none), isEmpty);
      },
    );

    test('paused open file, Play, no sound for 0.5 s: stalled shown', () async {
      await playing();
      await h.c.pause();
      await pump();
      h.engine.holdSound = true;
      await h.c.play();
      await pump();
      expect(now(), _is(LoadingKind.none));
      await fire(_show);
      expect(now(), _is(LoadingKind.stalled, shown: true));
    });
  });

  group('ends at once', () {
    test('Pause', () async {
      await make();
      await openShown();
      await h.c.pause();
      await pump();
      expect(now(), _is(LoadingKind.none));
      expect(h.loadingTicker.made.every((t) => t.cancelled), isTrue);
    });

    test('Stop', () async {
      await make();
      await openShown();
      await h.c.stop();
      await pump();
      expect(now(), _is(LoadingKind.none));
    });

    test('sleep stop', () async {
      await make();
      await openShown();
      await h.c.sleepPause();
      await pump();
      expect(now(), _is(LoadingKind.none));
    });

    test('focus denied', () async {
      await make();
      h.focus.grant = false;
      h.engine.holdSound = true;
      await h.play();
      await pump();
      expect(h.c.intent, PlayIntent.paused);
      expect(now(), _is(LoadingKind.none));
    });

    test('queue end', () async {
      await make(tracks: 1);
      await openShown();
      final token = h.loadedToken;
      h.engine.emit(EngineLoaded(token, const Duration(seconds: 200)));
      await pump();
      h.engine.emit(EngineEnded(token));
      await pump();
      expect(now(), _is(LoadingKind.none));
    });

    test('failure of the only track', () async {
      await make(tracks: 1);
      await openShown();
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await pump();
      expect(now(), _is(LoadingKind.none));
      expect(h.loadingTicker.made.every((t) => t.cancelled), isTrue);
    });

    test('dispose leaves no timer', () async {
      await make();
      await openShown();
      expect(h.loadingTicker.made.any((t) => !t.cancelled), isTrue);
      await h.c.dispose();
      expect(h.loadingTicker.made.every((t) => t.cancelled), isTrue);
    });
  });

  group('restored session', () {
    Future<void> saved(Harness h) async {
      final items = await QueueRepository(h.db).replace(h.tracks, 1000);
      await h.settings.write('playback.queue.current_entry', items[2].entryId);
      await h.settings.write('playback.position_ms', 30000);
    }

    test('paused: none; Play: opening at the saved position', () async {
      await make(prepare: saved);
      await pump();
      expect(now(), _is(LoadingKind.none));
      h.engine.holdSound = true;
      await h.c.play();
      await pump();
      expect(now(), _is(LoadingKind.opening));
      expect(now().entryId, entry());
      expect(h.engine.lastStart, const Duration(seconds: 30));
    });
  });

  group('core-idle held wrong', () {
    test('forward ticks end the loading and it stays ended', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      expect(now(), _is(LoadingKind.stalled));
      h.engine.tickPosition(const Duration(seconds: 1));
      await pump();
      expect(now(), _is(LoadingKind.none));
      h.engine.tickPosition(const Duration(seconds: 2));
      await pump();
      expect(now(), _is(LoadingKind.none));
      expect(seen.last.kind, LoadingKind.none);
    });

    test('a tick at the target of a pending seek does not count', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      await h.c.seek(const Duration(seconds: 60));
      await pump();
      h.engine.tickPosition(const Duration(seconds: 60));
      await pump();
      expect(now(), _is(LoadingKind.stalled));
      h.engine.tickPosition(const Duration(seconds: 61));
      await pump();
      expect(now(), _is(LoadingKind.none));
    });
  });

  group('total time', () {
    test(
      'a remote song of known length publishes it from the first reconcile',
      () async {
        await make(tracks: 0, remote: 2);
        h.engine.holdSound = true;
        await h.play();
        await pump();
        expect(now(), _is(LoadingKind.opening));
        expect(positions.last.duration, const Duration(milliseconds: 200000));
        expect(positions.last.seekable, isFalse);
        expect(positions.last.seekDuration, isNull);
      },
    );

    test('an unknown length stays null', () async {
      await make(tracks: 0, remote: 2, remoteDurationMs: null);
      h.engine.holdSound = true;
      await h.play();
      await pump();
      expect(positions.last.duration, isNull);
    });

    test('once open, the engine length and a seekable bar', () async {
      await make(tracks: 0, remote: 2);
      await h.play();
      await pump();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 210)));
      await pump();
      expect(positions.last.duration, const Duration(seconds: 210));
      expect(positions.last.seekable, isTrue);
      expect(positions.last.seekDuration, const Duration(seconds: 210));
    });
  });

  group('slow source notice', () {
    late List<PlaybackNotice> notices;

    Future<void> makeWithNotices({int tracks = 0, int remote = 2}) async {
      await make(tracks: tracks, remote: remote);
      notices = [];
      h.c.notices.listen(notices.add);
    }

    List<SourceSlow> slow() => notices.whereType<SourceSlow>().toList();

    test('nothing before the slow clock, one when it runs', () async {
      await makeWithNotices();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await fire(_show);
      expect(slow(), isEmpty);
      await fire(_slow);
      expect(slow(), hasLength(1));
      expect(slow().single.sourceName, 'Zing');
      // Loading goes on.
      expect(now().kind, isNot(LoadingKind.none));
    });

    test('once per load: opening to stalled starts no second clock', () async {
      await makeWithNotices();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await fire(_slow);
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      expect(now().kind, LoadingKind.stalled);
      expect(
        h.loadingTicker.made.where((t) => t.length == _slow),
        hasLength(1),
      );
      expect(slow(), hasLength(1));
    });

    test('a stalled open file tells it too', () async {
      await makeWithNotices();
      await openShown();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      expect(now().kind, LoadingKind.stalled);
      await fire(_slow);
      expect(slow(), hasLength(1));
    });

    test('sound before the clock: nothing', () async {
      await makeWithNotices();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await sound(true);
      h.loadingTicker.fireCancelled();
      await pump();
      expect(slow(), isEmpty);
    });

    test('a pause before the clock: nothing', () async {
      await makeWithNotices();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await fire(_show);
      await h.c.pause();
      await pump();
      h.loadingTicker.fireCancelled();
      await pump();
      expect(slow(), isEmpty);
    });

    test('a local song never tells', () async {
      await makeWithNotices(tracks: 2, remote: 0);
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await fire(_slow);
      expect(slow(), isEmpty);
    });

    test('Next at 8 s: the new song has its own clock', () async {
      await makeWithNotices();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await fire(_show);
      await h.c.next();
      await pump();
      final live = h.loadingTicker.made
          .where((t) => t.length == _slow && !t.cancelled)
          .toList();
      expect(live, hasLength(1));
      expect(slow(), isEmpty);
      await fire(_slow);
      expect(slow(), hasLength(1));
    });

    test('a second long silence of the same load is quiet', () async {
      await makeWithNotices();
      await openShown();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await pump();
      await fire(_slow);
      expect(slow(), hasLength(1));
      await sound(true);
      await sound(false);
      await fire(_show);
      await fire(_slow);
      expect(slow(), hasLength(1));
    });

    test('Next and Retry-style reloads tell again', () async {
      await makeWithNotices(remote: 3);
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await fire(_slow);
      await h.c.next();
      await pump();
      await fire(_slow);
      expect(slow(), hasLength(2));
    });

    test('Play after a pause is a new load with a new clock', () async {
      await makeWithNotices();
      h.engine.holdSound = true;
      await h.play();
      await pump();
      await fire(_slow);
      await h.c.pause();
      await pump();
      await h.c.play();
      await pump();
      await fire(_slow);
      expect(slow(), hasLength(2));
    });
  });
}
