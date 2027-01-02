import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _length = Duration(minutes: 3);

void main() {
  late Harness h;
  late List<TransportView> seen;
  tearDown(() => h.close());

  Future<void> make({int remote = 0, int fadeOut = 0, int fadeIn = 0}) async {
    h = await Harness.create(
      remoteTracks: remote,
      remote: remote > 0 ? FakeRemotePlayback() : null,
    );
    await h.settings.write(fadeOutMsSetting.key, fadeOut);
    await h.settings.write(fadeInMsSetting.key, fadeIn);
    seen = [];
    h.c.transport.listen(seen.add);
  }

  /// Playing and open, 10 s in.
  Future<void> playing() async {
    await h.play();
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, _length));
    await h.settle();
    h.engine.tickPosition(const Duration(seconds: 10));
    await h.settle();
  }

  /// Playing, then paused by silence with a hold.
  Future<void> held() async {
    await playing();
    await h.c.pauseForSilence(hold: true);
    await h.settle();
    expect(seen.last.silenceHeld, isTrue);
    h.engine.commands.clear();
  }

  List<String> notVolume() =>
      h.engine.commands.where((c) => !c.startsWith('volume')).toList();

  group('pauseForSilence', () {
    setUp(() => make());

    test('overrules a pending play', () async {
      await playing();
      final before = h.c.overrules.value;
      await h.c.pauseForSilence(hold: true);
      expect(h.c.overrules.value, before + 1);
    });

    test(
      'pauses once, with the hold in the same event as the intent',
      () async {
        await playing();
        h.engine.commands.clear();
        seen.clear();
        await h.c.pauseForSilence(hold: true);
        await h.settle();
        expect(h.engine.commands, ['pause']);
        expect(h.c.intent, PlayIntent.paused);
        final paused = seen.where((t) => t.intent == PlayIntent.paused);
        expect(paused, isNotEmpty);
        expect(paused.every((t) => t.silenceHeld), isTrue);
      },
    );

    test('tells once, and only for a pause it made itself', () async {
      final notices = <PlaybackNotice>[];
      h.c.notices.listen(notices.add);
      await playing();
      await h.c.pause();
      await h.c.pauseForSilence(hold: true);
      await h.settle();
      expect(notices.whereType<PausedForSilence>(), isEmpty);
      await playing();
      await h.c.pauseForSilence(hold: false);
      await h.settle();
      expect(notices.whereType<PausedForSilence>(), hasLength(1));
    });

    test('without a hold it only pauses', () async {
      await playing();
      await h.c.pauseForSilence(hold: false);
      await h.settle();
      expect(h.c.intent, PlayIntent.paused);
      expect(seen.last.silenceHeld, isFalse);
    });

    test('does nothing unless playing', () async {
      await h.c.pauseForSilence(hold: true);
      await h.settle();
      expect(seen.where((t) => t.silenceHeld), isEmpty);
      await playing();
      await h.c.pause();
      await h.settle();
      await h.c.pauseForSilence(hold: true);
      await h.settle();
      expect(seen.last.silenceHeld, isFalse);
    });

    test('saves the position as a pause does', () async {
      await playing();
      await h.c.pauseForSilence(hold: true);
      await h.settle();
      expect(readSetting(h.settings, positionMsSetting), 10000);
    });

    test('does nothing after dispose, without an error', () async {
      await playing();
      await h.c.dispose();
      await h.c.pauseForSilence(hold: true);
      await h.c.resumeFromSilence(null);
      await h.c.dropSilenceHold();
      expect(h.c.intent, PlayIntent.playing);
    });
  });

  test('no fade-out ramp although one is set', () async {
    await make(fadeOut: 1000);
    await playing();
    h.engine.commands.clear();
    await h.c.pauseForSilence(hold: true);
    await h.settle();
    expect(h.engine.commands, ['pause']);
  });

  group('resumeFromSilence', () {
    setUp(() => make());

    test('plays the same entry again and clears the hold', () async {
      await held();
      await h.c.resumeFromSilence(null);
      await h.settle();
      expect(h.c.intent, PlayIntent.playing);
      expect(seen.last.silenceHeld, isFalse);
      expect(notVolume(), contains('play'));
    });

    test('nothing without a hold', () async {
      await playing();
      await h.c.pause();
      await h.settle();
      h.engine.commands.clear();
      await h.c.resumeFromSilence(null);
      await h.settle();
      expect(h.c.intent, PlayIntent.paused);
      expect(notVolume(), isEmpty);
    });

    test('limit: just inside, just over, zero, none, clock back', () async {
      Future<PlayIntent> after(int passMs, Duration? limit) async {
        await held();
        h.now += passMs;
        await h.c.resumeFromSilence(limit);
        await h.settle();
        final out = h.c.intent;
        await h.c.pause();
        await h.settle();
        return out;
      }

      const five = Duration(minutes: 5);
      expect(await after(300000, five), PlayIntent.playing);
      expect(await after(300001, five), PlayIntent.paused);
      expect(seen.last.silenceHeld, isFalse, reason: 'over the limit drops it');
      expect(await after(0, Duration.zero), PlayIntent.playing);
      expect(await after(1, Duration.zero), PlayIntent.paused);
      expect(await after(86400000 * 3, null), PlayIntent.playing);
      expect(await after(-5000, five), PlayIntent.playing);
    });

    test('a jump forward of the clock counts', () async {
      await held();
      h.now += const Duration(hours: 2).inMilliseconds;
      await h.c.resumeFromSilence(const Duration(minutes: 60));
      await h.settle();
      expect(h.c.intent, PlayIntent.paused);
    });
  });

  test('fade-in applies on resume when set', () async {
    await make(fadeIn: 1000);
    await held();
    await h.c.resumeFromSilence(null);
    await h.settle();
    expect(h.c.intent, PlayIntent.playing);
    expect(
      h.engine.commands.where((c) => c.startsWith('volume:0')),
      isNotEmpty,
    );
  });

  group('what keeps and what clears the hold', () {
    setUp(() => make());

    final keeping = <String, Future<void> Function()>{
      'enqueue': () => h.c.enqueue([h.tracks.last]),
      'playNext': () => h.c.playNext([h.tracks.last]),
      'seek': () => h.c.seek(const Duration(seconds: 30)),
      'setVolume': () => h.c.setVolume(60),
      'setSpeed': () => h.c.setSpeed(1.5),
      'setSongSpeed': () =>
          h.c.setSongSpeed(h.c.queueState.currentItem!.trackId, on: true),
      'setRepeat': () => h.c.setRepeat(RepeatMode.all),
      'move': () => h.c.move(h.c.queueState.items.last.entryId, 3),
    };

    test('queue edits, seek, volume, speed and repeat keep it', () async {
      for (final e in keeping.entries) {
        await held();
        await e.value();
        await h.settle();
        expect(seen.last.silenceHeld, isTrue, reason: e.key);
        await h.c.dropSilenceHold();
      }
    });

    final clearing = <String, Future<void> Function()>{
      'next': () => h.c.next(),
      'play': () => h.c.play(),
      'pause': () => h.c.pause(),
      'playPause': () => h.c.playPause(),
      'stop': () => h.c.stop(),
      'playEntry': () => h.c.playEntry(h.c.queueState.items.last.entryId),
      'playTracks': () => h.c.playTracks(h.tracks, startIndex: 2, context: ctx),
      'remove current': () => h.c.remove({h.c.queueState.currentItem!.entryId}),
      'clearQueue': () => h.c.clearQueue(),
      'dropSilenceHold': () => h.c.dropSilenceHold(),
    };

    test('every command that changes the play state clears it', () async {
      for (final e in clearing.entries) {
        await held();
        await e.value();
        await h.settle();
        expect(seen.last.silenceHeld, isFalse, reason: e.key);
        await h.c.stop();
        await h.settle();
      }
    });

    test('an undo that changes the entry clears it', () async {
      await held();
      final token = await h.c.remove({h.c.queueState.currentItem!.entryId});
      await h.settle();
      expect(seen.last.silenceHeld, isFalse);
      await h.c.undo(token!);
      await h.settle();
      expect(seen.last.silenceHeld, isFalse);
      await h.c.resumeFromSilence(null);
      await h.settle();
      expect(h.c.intent, isNot(PlayIntent.playing));
    });
  });

  test(
    'a remote song that is loading stops, and loads again on resume',
    () async {
      await make(remote: 3);
      h.engine.holdSound = true;
      await h.play();
      await h.settle();
      await h.c.pauseForSilence(hold: true);
      await h.settle();
      expect(h.c.intent, PlayIntent.paused);
      expect(seen.last.silenceHeld, isTrue);
      final loads = h.engine.loads.length;
      h.engine.holdSound = false;
      await h.c.resumeFromSilence(null);
      await h.settle();
      expect(h.c.intent, PlayIntent.playing);
      expect(h.engine.loads.length, greaterThan(loads));
    },
  );
}
