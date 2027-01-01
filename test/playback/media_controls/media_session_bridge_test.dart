import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/media_controls/android_audio_session_port.dart';
import 'package:hilody/src/platform/data/media_controls/android_media_controls.dart';
import 'package:hilody/src/platform/data/media_controls/android_media_handler.dart';
import 'package:hilody/src/platform/data/media_controls/mpris/mpris_object.dart';
import 'package:hilody/src/playback/data/db_song_speed_store.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/online/data/cache/cover_names.dart';
import 'package:hilody/src/online/data/cache/disk_lru.dart';
import 'package:hilody/src/platform/data/media_controls/mpris/mpris_properties.dart';
import 'package:hilody/src/platform/domain/media_controls.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/state/media_session_bridge.dart';
import 'package:logging/logging.dart';

import '../../support/async_settle.dart';
import '../../support/fake_remote_covers.dart';
import '../support/fake_remote_playback.dart';
import '../support/controller_harness.dart';

class FakeControls implements MediaControls {
  final log = <String>[];
  final updates = <(MediaControlsItem?, MediaControlsState)>[];
  final positions = <Duration>[];
  final seeks = <Duration>[];
  final commandCtrl = StreamController<MediaCommand>.broadcast();
  bool grant = true;
  bool hang = false;
  int starts = 0;

  @override
  Future<void> start() async {
    starts++;
    log.add('start');
  }

  @override
  Future<void> update(MediaControlsItem? item, MediaControlsState state) async {
    updates.add((item, state));
    log.add('update');
  }

  @override
  void updatePosition(Duration position) => positions.add(position);

  final playingUpdates = <bool>[];

  @override
  void updatePlaying(bool playing) => playingUpdates.add(playing);

  @override
  void seeked(Duration position) {
    seeks.add(position);
    log.add('seeked');
  }

  @override
  Stream<MediaCommand> get commands => commandCtrl.stream;

  @override
  Future<bool> activate() {
    if (hang) return Completer<bool>().future;
    return Future.value(grant);
  }

  @override
  Future<void> deactivate() async => log.add('deactivate');

  int cancelledResumes = 0;

  @override
  void cancelPendingResume() => cancelledResumes++;

  @override
  Future<void> dispose() async {}
}

class _ThrowingControls extends FakeControls {
  @override
  void cancelPendingResume() => throw StateError('no session');
}

const _coverKey = 'ab/0123456789abcdef0123456789abcdef';

void main() {
  late Harness h;
  late FakeControls controls;
  late MediaSessionBridge bridge;
  late Directory dir;
  var artExists = false;
  var infoFails = false;
  Completer<void>? infoGate;

  Future<void> make({
    bool startOnRestore = false,
    Future<void> Function(Harness h)? prepare,
    Duration focusTimeout = const Duration(seconds: 2),
    int remoteTracks = 0,
    RemoteCoverLoad Function(RemoteTrackInfo remote)? remoteArtOf,
  }) async {
    h = await Harness.create(
      prepare: prepare,
      remoteTracks: remoteTracks,
      remote: remoteTracks > 0 ? FakeRemotePlayback() : null,
    );
    controls = FakeControls();
    dir = Directory.systemTemp.createTempSync('hilody-bridge');
    bridge = MediaSessionBridge(
      controls: controls,
      infoOf: (id) async {
        await infoGate?.future;
        if (infoFails) throw StateError('no database');
        return (await loadTrackInfos(h.db, [id])).firstOrNull;
      },
      artPathOf: (key) {
        final path = '${dir.path}/$key.jpg';
        return artExists ? path : null;
      },
      remoteArtOf: remoteArtOf,
      startOnRestore: startOnRestore,
      window: const Duration(milliseconds: 10),
      focusTimeout: focusTimeout,
    );
    bridge.attach(h.c);
  }

  setUp(() {
    artExists = false;
    infoGate = null;
    infoFails = false;
  });
  tearDown(() async {
    bridge.dispose();
    await h.close();
    dir.deleteSync(recursive: true);
  });

  /// Lets the controller finish, sends what the bridge holds right now and
  /// lets the controller finish again: no sleeping.
  Future<void> settleAll() async {
    await h.settle();
    await bridge.flush();
    await h.settle();
    await bridge.flush();
  }

  group('speed', () {
    test(
      'a change reaches the controls with the position it came at',
      () async {
        await make();
        await h.play();
        await settleAll();
        h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
        await settleAll();
        h.engine.tickPosition(const Duration(seconds: 42));
        await settleAll();
        expect(controls.updates.last.$2.speed, 1);
        await h.c.setSpeed(1.5);
        await settleAll();
        final s = controls.updates.last.$2;
        expect(s.speed, 1.5);
        expect(s.position, const Duration(seconds: 42));
        expect(s.playing, isTrue);
      },
    );

    test('a system speed request sets and snaps the speed', () async {
      await make();
      await h.play();
      await settleAll();
      controls.commandCtrl.add(const SetSpeed(1.52));
      await settleAll();
      expect(controls.updates.last.$2.speed, 1.5);
      expect(h.engine.speeds.last, 1.5);
    });

    test(
      'MPRIS Rate writes only the own speed and advances with the item',
      () async {
        await make();
        await h.play();
        await settleAll();
        await h.c.setSongSpeed(h.tracks.first, on: true);
        final obj = MprisObject(
          snapshot: () => (
            item: controls.updates.last.$1,
            state: controls.updates.last.$2,
            position: controls.positions.last,
          ),
          post: controls.commandCtrl.add,
          isActive: () => true,
        );
        final general = h.settings.read(speedSetting.key);
        await obj.setProperty(
          mprisPlayerInterface,
          'Rate',
          const DBusDouble(1.5),
        );
        await settleAll();
        await h.c.flushPlayback();
        expect(h.settings.read(speedSetting.key), general);
        expect(await DbSongSpeedStore(h.db).loadAll(), {h.tracks.first: 1.5});
        expect(controls.updates.last.$2.speed, 1.5);
        h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
        await settleAll();
        h.engine.tickPosition(const Duration(seconds: 48));
        await settleAll();
        final next = h.engine.nexts.last!.token;
        controls.updates.clear();
        h.engine.emit(EngineAdvanced(next));
        await settleAll();
        expect(controls.updates, isNotEmpty);
        for (final (item, state) in controls.updates) {
          expect(item!.id, '${next.entryId}');
          expect(state.speed, 1);
          expect(state.position, Duration.zero);
        }
      },
    );

    test(
      'a slow metadata lookup cannot publish the old item at a new speed',
      () async {
        await make();
        await h.play();
        await h.c.setSongSpeed(h.tracks.first, on: true);
        await h.c.setSpeed(1.5);
        await settleAll();
        controls.updates.clear();
        infoGate = Completer<void>();
        await h.c.next();
        await h.settle();
        final pending = bridge.flush();
        await h.c.next();
        await h.settle();
        infoGate!.complete();
        await pending;
        await settleAll();
        expect(controls.updates, isNotEmpty);
        for (final (item, state) in controls.updates) {
          expect(item!.id, '${h.c.queueState.currentItem!.entryId}');
          expect(state.speed, 1);
        }
      },
    );

    test('a renamed song reaches the controls without moving it', () async {
      await make();
      await h.play();
      await settleAll();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
      await settleAll();
      h.engine.tickPosition(const Duration(seconds: 42));
      await settleAll();
      final before = controls.updates.last;
      final loads = h.engine.loads.length;
      await h.db.customStatement(
        "UPDATE tracks SET title = 'Renamed' WHERE id = ?",
        [h.tracks.first.value],
      );
      bridge.tracksChanged();
      await settleAll();
      final (item, state) = controls.updates.last;
      expect(item!.title, 'Renamed');
      expect(item.id, before.$1!.id);
      expect(state.position, const Duration(seconds: 42));
      expect(state.playing, before.$2.playing);
      expect(h.engine.loads, hasLength(loads));
      expect(h.engine.commands.where((c) => c.startsWith('seek')), isEmpty);
    });

    test('a speed that did not change publishes nothing', () async {
      await make();
      await h.play();
      await settleAll();
      await h.c.setSpeed(1.5);
      await settleAll();
      final n = controls.updates.length;
      await h.c.setSpeed(1.5);
      await settleAll();
      expect(controls.updates.length, n);
    });
  });

  group('loading', () {
    Future<void> openRemote() async {
      await make(remoteTracks: 2);
      h.engine.holdSound = true;
      await h.play();
      await settleAll();
      h.loadingTicker.fireFor(const Duration(milliseconds: 500));
      await settleAll();
    }

    test('a load that is shown reaches the controls; sound ends it', () async {
      await openRemote();
      final loading = controls.updates.last.$2;
      expect(loading.loading, isTrue);
      // The intent stays: the button is still Pause.
      expect(loading.playing, isTrue);
      h.engine.setSounding(true);
      await settleAll();
      expect(controls.updates.last.$2.loading, isFalse);
      expect(controls.updates.last.$2.playing, isTrue);
    });

    test('a short local load is never published', () async {
      await make();
      await h.play();
      await settleAll();
      expect(controls.updates, isNotEmpty);
      expect(controls.updates.every((u) => u.$2.loading), isFalse);
    });

    test('a local load held for 300 ms is not published', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await settleAll();
      // The 0.5 s clock is not due: the bridge flushed what it held.
      expect(controls.updates, isNotEmpty);
      h.engine.setSounding(true);
      await settleAll();
      expect(controls.updates, isNotEmpty);
      expect(controls.updates.every((u) => !u.$2.loading), isTrue);
    });

    test('canSeek follows opening before the ring shows', () async {
      await make(remoteTracks: 2);
      h.engine.holdSound = true;
      await h.play();
      await settleAll();
      final s = controls.updates.last.$2;
      expect(s.loading, isFalse);
      expect(s.canSeek, isFalse);
    });

    test('canSeek is false while opening and true while stalled', () async {
      await openRemote();
      expect(controls.updates.last.$2.canSeek, isFalse);
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await settleAll();
      final stalled = controls.updates.last.$2;
      expect(stalled.loading, isTrue);
      expect(stalled.canSeek, isTrue);
    });
  });

  group('updates', () {
    test(
      'silence publishes Paused once at the current position and keeps focus',
      () async {
        await make();
        await h.play();
        await settleAll();
        h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
        await settleAll();
        const at = Duration(seconds: 42);
        h.engine.tickPosition(at);
        await settleAll();
        controls.updates.clear();
        await h.c.pauseForSilence(hold: true);
        await settleAll();
        await h.c.dropSilenceHold();
        await settleAll();
        final (item, state) = controls.updates.single;
        expect(state.playing, isFalse);
        expect(state.stopped, isFalse);
        expect(state.position, at);
        expect(mprisPlaybackStatus(item, state), 'Paused');
        expect(h.focus.deactivations, 0);
      },
    );

    test('one update per burst of changes, none for a repeat', () async {
      await make();
      await h.play(start: 1);
      await settleAll();
      expect(controls.updates, hasLength(1));
      final (item, state) = controls.updates.single;
      expect(item!.title, 'T1');
      expect(state.playing, isTrue);
      expect(state.stopped, isFalse);
      expect(state.canNext, isTrue);
      expect(state.canPrevious, isTrue);

      // Several changes inside one window: shuffle, repeat, volume.
      await h.c.setShuffle(true);
      await h.c.setRepeat(RepeatMode.all);
      await h.c.setVolume(50);
      await settleAll();
      expect(controls.updates, hasLength(2));
      final s = controls.updates.last.$2;
      expect(s.shuffle, isTrue);
      expect(s.repeat, MediaRepeat.playlist);
      expect(s.volume, 0.5);

      // The same state again sends nothing.
      await h.c.setVolume(50);
      await settleAll();
      expect(controls.updates, hasLength(2));
    });

    test('a new track and a new length are separate, changed items', () async {
      await make();
      await h.play();
      await settleAll();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await settleAll();
      h.engine.tickPosition(const Duration(seconds: 1));
      await settleAll();
      expect(controls.updates.last.$1!.duration, const Duration(seconds: 200));
      expect(controls.updates.last.$2.canSeek, isTrue);
      final before = controls.updates.length;
      await h.c.next();
      await settleAll();
      expect(controls.updates.length, greaterThan(before));
      expect(controls.updates.last.$1!.title, 'T1');
    });

    test('position ticks are stored but never trigger an update', () async {
      await make();
      await h.play();
      await settleAll();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await settleAll();
      final before = controls.updates.length;
      for (var s = 1; s <= 20; s++) {
        h.engine.tickPosition(Duration(seconds: s));
      }
      await settleAll();
      expect(controls.updates.length, before);
      expect(controls.positions.last, const Duration(seconds: 20));
    });

    test('art is published only when the file exists', () async {
      await make(
        prepare: (x) async {
          await x.db.customStatement(
            "UPDATE tracks SET cover_key = '$_coverKey'",
          );
        },
      );
      await h.play();
      await settleAll();
      expect(controls.updates.last.$1!.artUri, isNull);
      artExists = true;
      await h.c.next();
      await settleAll();
      expect(
        controls.updates.last.$1!.artUri,
        Uri.file('${dir.path}/$_coverKey.jpg'),
      );
      expect(controls.updates.last.$1!.artUri!.scheme, 'file');
    });

    test('stopped and empty states', () async {
      await make();
      await settleAll();
      expect(controls.updates, isEmpty, reason: 'nothing to say yet');
      await h.play();
      await settleAll();
      await h.c.stop();
      await settleAll();
      final s = controls.updates.last.$2;
      expect(s.stopped, isTrue);
      expect(s.playing, isFalse);
      expect(s.started, isFalse);
      expect(controls.updates.last.$1, isNotNull);
    });

    test('canNext is false at the last entry without repeat', () async {
      await make();
      await h.play(start: 5);
      await settleAll();
      expect(controls.updates.last.$2.canNext, isFalse);
      expect(controls.updates.last.$2.canPrevious, isTrue);
    });
  });

  test(
    'an empty queue publishes nothing; the first track still does',
    () async {
      await make(startOnRestore: true);
      // Attached with nothing loaded: well past the window, nothing was sent
      // and the controls were not started.
      // reuse-ok: test-real-sleep: negative-past-interval: outlasts the bridge window (10 ms in make() above) so a late publish would show; the log check follows
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(controls.log, isEmpty);
      expect(controls.starts, 0);

      await h.play();
      await h.settle();
      await until(() => controls.updates.isNotEmpty);
      expect(controls.updates.single.$1!.title, 'T0');
      expect(controls.starts, 1);
    },
  );

  test('the window timer sends changes on its own', () async {
    await make();
    await h.play();
    await h.settle();
    await until(() => controls.updates.isNotEmpty);
    expect(controls.updates.single.$1!.title, 'T0');
  });

  group('seeks', () {
    test('seeked waits for an update that is already running', () async {
      await make();
      await h.play();
      await settleAll();
      controls.log.clear();
      infoGate = Completer<void>();
      await h.c.next();
      await h.settle();
      unawaited(bridge.flush()); // blocks on the track lookup
      final seek = h.c.seek(const Duration(seconds: 30));
      await h.settle();
      expect(controls.log, isEmpty, reason: 'nothing may go out yet');
      infoGate!.complete();
      await seek;
      await until(() => controls.log.contains('seeked'));
      expect(controls.log, ['update', 'seeked']);
      expect(controls.updates.last.$1!.title, 'T1');
    });

    test('seeked goes out after the pending update', () async {
      await make();
      await h.play();
      await settleAll();
      controls.log.clear();
      await h.c.next(); // a change waiting in the window
      await h.c.seek(const Duration(seconds: 30));
      await settleAll();
      expect(controls.log, ['update', 'seeked']);
      expect(controls.seeks.single, const Duration(seconds: 30));
    });
  });

  group('start', () {
    test(
      'without startOnRestore the controls start at the first play',
      () async {
        await make(prepare: _saved);
        await settleAll();
        expect(controls.starts, 0);
        await h.c.play();
        await settleAll();
        expect(controls.starts, 1);
        expect(controls.updates.last.$2.started, isTrue);
      },
    );

    test(
      'startOnRestore starts them once the restored entry is known',
      () async {
        await make(startOnRestore: true, prepare: _saved);
        await settleAll();
        expect(controls.starts, 1);
        expect(controls.log.first, 'start');
        final (item, state) = controls.updates.last;
        expect(item!.title, 'T2');
        expect(state.playing, isFalse);
        expect(state.started, isFalse, reason: 'nothing played yet');
        expect(state.canPlay, isTrue);
        // Never twice.
        await h.c.play();
        await settleAll();
        expect(controls.starts, 1);
      },
    );

    test('an empty queue starts nothing', () async {
      await make(startOnRestore: true);
      await settleAll();
      expect(controls.starts, 0);
    });
  });

  group('repeat mapping', () {
    Future<MediaRepeat> shown() async {
      await settleAll();
      return controls.updates.last.$2.repeat;
    }

    test('the modes reach the controls as none, track and playlist', () async {
      await make();
      await h.play(start: 1);
      await settleAll();
      expect(await shown(), MediaRepeat.none);
      await h.c.setRepeat(RepeatMode.one);
      expect(await shown(), MediaRepeat.track);
      await h.c.setRepeat(RepeatMode.all);
      expect(await shown(), MediaRepeat.playlist);
      await h.c.setRepeat(RepeatMode.allShuffled);
      expect(await shown(), MediaRepeat.playlist);
      await h.c.setRepeat(RepeatMode.off);
      expect(await shown(), MediaRepeat.none);
    });

    test('a counted repeat shows as track whatever the base is', () async {
      await make();
      await h.play(start: 1);
      await settleAll();
      await h.c.setRepeatTimes(3);
      expect(await shown(), MediaRepeat.track);
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.c.setRepeatTimes(3);
      expect(await shown(), MediaRepeat.track);
      await h.c.setRepeatTimes(0);
      expect(await shown(), MediaRepeat.playlist);
    });

    Future<void> send(MediaRepeat r) async {
      controls.commandCtrl.add(SetRepeat(r));
      await settleAll();
    }

    test(
      'the system asks: track is endless one, playlist all, none off',
      () async {
        await make();
        await h.play(start: 1);
        await settleAll();
        await send(MediaRepeat.track);
        expect(h.c.queueState.repeat, RepeatMode.one);
        await send(MediaRepeat.playlist);
        expect(h.c.queueState.repeat, RepeatMode.all);
        await send(MediaRepeat.none);
        expect(h.c.queueState.repeat, RepeatMode.off);
      },
    );

    test('asking for what is shown keeps the mode behind it', () async {
      await make();
      await h.play(start: 1);
      await settleAll();
      await h.c.setRepeat(RepeatMode.allShuffled);
      await settleAll();
      await send(MediaRepeat.playlist);
      expect(h.c.queueState.repeat, RepeatMode.allShuffled);

      await h.c.setRepeatTimes(2);
      await settleAll();
      await send(MediaRepeat.track);
      expect((await h.c.queueView.first).repeatTimes, 2, reason: 'count kept');
    });

    test(
      'playlist over a count on a wrapping base only ends the count',
      () async {
        await make();
        await h.play(start: 1);
        await settleAll();
        await h.c.setRepeat(RepeatMode.allShuffled);
        await h.c.setRepeatTimes(2);
        await send(MediaRepeat.playlist);
        expect((await h.c.queueView.first).repeatTimes, 0);
        expect(h.c.queueState.repeat, RepeatMode.allShuffled);
      },
    );

    test('playlist over a count on stop-at-the-end sets repeat all', () async {
      await make();
      await h.play(start: 1);
      await settleAll();
      await h.c.setRepeatTimes(2);
      await send(MediaRepeat.playlist);
      expect(h.c.queueState.repeat, RepeatMode.all);
      expect((await h.c.queueView.first).repeatTimes, 0);
    });

    test(
      'canNext is true on the last entry under both repeat-all modes',
      () async {
        await make();
        await h.play(start: 5);
        await settleAll();
        expect(controls.updates.last.$2.canNext, isFalse);
        await h.c.setRepeat(RepeatMode.allShuffled);
        await settleAll();
        expect(controls.updates.last.$2.canNext, isTrue);
      },
    );
  });

  group('commands', () {
    test('map to controller methods', () async {
      await make();
      await h.play();
      await settleAll();
      controls.commandCtrl.add(const Pause());
      await settleAll();
      expect(h.c.intent, PlayIntent.paused);
      controls.commandCtrl.add(const Play());
      await settleAll();
      expect(h.c.intent, PlayIntent.playing);
      controls.commandCtrl.add(const PlayPause());
      await settleAll();
      expect(h.c.intent, PlayIntent.paused);
      controls.commandCtrl.add(const Next());
      await settleAll();
      expect(h.c.queueState.current, 1);
      controls.commandCtrl.add(const Previous());
      await settleAll();
      expect(h.c.queueState.current, 0);
      controls.commandCtrl.add(const SetShuffle(true));
      controls.commandCtrl.add(const SetRepeat(MediaRepeat.track));
      controls.commandCtrl.add(const SetVolume(0.25));
      await settleAll();
      expect(h.c.queueState.shuffled, isTrue);
      expect(h.c.queueState.repeat, RepeatMode.one);
      expect(h.engine.commands, contains('volume:25'));
    });

    test(
      'Pause fades out when a fade is set; immediate Pause does not',
      () async {
        await make();
        await h.settings.write(fadeOutMsSetting.key, 300);
        await h.play();
        await settleAll();
        h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
        await settleAll();
        h.engine.commands.clear();

        controls.commandCtrl.add(const Pause());
        await settleAll();
        expect(h.c.intent, PlayIntent.paused);
        expect(h.engine.commands, isEmpty, reason: 'the ramp has not ended');

        h.stallMs += 100;
        h.ticker.fireFor(const Duration(milliseconds: 25));
        await settleAll();
        expect(h.engine.commands, ['volume:67']);

        // An unplugged cable during the ramp cuts it short: one pause.
        controls.commandCtrl.add(const Pause(immediate: true));
        await settleAll();
        expect(h.engine.commands, ['volume:67', 'pause', 'volume:100']);
        h.stallMs += 1000;
        h.ticker.fire();
        await settleAll();
        expect(h.engine.commands, ['volume:67', 'pause', 'volume:100']);

        controls.commandCtrl.add(const Play());
        await settleAll();
        h.engine.commands.clear();
        controls.commandCtrl.add(const Pause(immediate: true));
        await settleAll();
        expect(h.engine.commands, ['pause']);
      },
    );

    test('the end of a fade-out announces the position again', () async {
      await make();
      await h.settings.write(fadeOutMsSetting.key, 300);
      await h.play();
      await settleAll();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
      await settleAll();
      h.engine.tickPosition(const Duration(seconds: 42));
      await settleAll();
      controls.commandCtrl.add(const Pause());
      await settleAll();
      final before = controls.seeks.length;
      h.stallMs += 300;
      h.ticker.fireFor(const Duration(milliseconds: 25));
      await settleAll();
      expect(controls.seeks.length, before + 1);
      expect(controls.seeks.last, const Duration(seconds: 42));
    });

    test('Previous follows the previous button policy', () async {
      await make();
      await h.settings.write(
        previousButtonSetting.key,
        previousButtonSetting.encode(PreviousButtonPolicy.restartAfter3s),
      );
      await h.play(start: 1);
      await settleAll();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
      await settleAll();
      h.engine.tickPosition(const Duration(seconds: 10));
      await settleAll();
      controls.commandCtrl.add(const Previous());
      await settleAll();
      expect(h.c.queueState.current, 1, reason: 'restart, not previous');
      expect(h.engine.commands.last, startsWith('seek:0'));
    });

    test('parallel Next and Stop go through the chain: ends stopped', () async {
      await make();
      await h.play();
      await settleAll();
      controls.commandCtrl.add(const Next());
      controls.commandCtrl.add(const Stop());
      await settleAll();
      expect(h.c.intent, PlayIntent.stopped);
      expect(h.c.queueState.current, 1);
    });

    test('Seek is relative; SetPosition needs the current entry', () async {
      await make();
      await h.play();
      await settleAll();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await settleAll();
      h.engine.tickPosition(const Duration(seconds: 10));
      await settleAll();
      controls.commandCtrl.add(const Seek(Duration(seconds: 5)));
      await settleAll();
      expect(h.engine.commands, contains('seek:15000'));
      final entry = h.c.queueState.currentItem!.entryId;
      controls.commandCtrl.add(
        SetPosition('${entry + 99}', const Duration(seconds: 90)),
      );
      await settleAll();
      expect(h.engine.commands, isNot(contains('seek:90000')));
      controls.commandCtrl.add(
        SetPosition('$entry', const Duration(seconds: 90)),
      );
      await settleAll();
      expect(h.engine.commands, contains('seek:90000'));
    });

    test('a failing command is logged and the bridge goes on', () async {
      await make();
      await h.play();
      await settleAll();
      final logs = <LogRecord>[];
      final prevLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(() async {
        await sub.cancel();
        Logger.root.level = prevLevel;
      });

      await h.c.dispose(); // commands now fail with a closed chain
      controls.commandCtrl.add(const Next());
      await pumpEventQueue();
      expect(
        logs.where(
          (r) =>
              r.loggerName == 'MediaSessionBridge' &&
              r.level == Level.WARNING &&
              r.message.contains('media command'),
        ),
        hasLength(1),
      );

      final live = await Harness.create();
      addTearDown(live.close);
      await live.play();
      await live.settle();
      bridge.attach(live.c);
      await pumpEventQueue();
      controls.commandCtrl.add(const Pause());
      await pumpEventQueue();
      await live.settle();
      expect(live.c.intent, PlayIntent.paused);
    });

    test(
      'non-immediate Pause cancels pending resume; immediate Pause does not',
      () async {
        await make();
        await h.play();
        await settleAll();
        controls.commandCtrl.add(const Pause(immediate: true));
        await settleAll();
        expect(controls.cancelledResumes, 0);
        await h.c.play();
        await settleAll();
        controls.commandCtrl.add(const Pause());
        await settleAll();
        expect(controls.cancelledResumes, 1);
      },
    );

    test(
      'a forced pause overrules a pending play, the user\'s does not',
      () async {
        await make();
        await h.play();
        await settleAll();
        controls.commandCtrl.add(const Pause());
        await settleAll();
        expect(h.c.overrules.value, 0);
        controls.commandCtrl.add(const Pause(immediate: true));
        await settleAll();
        expect(h.c.overrules.value, 1);
      },
    );

    test('user pause during an Android interruption cancels the resume at interruption end', () async {
      await make();
      final handler = AndroidMediaHandler();
      final session = _FakeAudioSession();
      final recording = _RecordingControls(handler, session);
      final androidBridge = MediaSessionBridge(
        controls: recording,
        infoOf: (id) async => (await loadTrackInfos(h.db, [id])).firstOrNull,
        artPathOf: (_) => null,
        window: Duration.zero,
      );
      addTearDown(() async {
        androidBridge.dispose();
        await recording.dispose();
        await session.close();
      });
      androidBridge.attach(h.c);

      await h.play();
      await h.settle();
      await androidBridge.flush();

      session.interruption.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await pumpEventQueue();
      await h.settle();
      await androidBridge.flush();
      expect(h.c.intent, PlayIntent.paused);

      await handler.pause();
      await pumpEventQueue();
      await h.settle();
      await androidBridge.flush();

      session.interruption.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await pumpEventQueue();
      await h.settle();
      await androidBridge.flush();

      expect(recording.commandsSeen, isNot(contains(isA<Play>())));
      expect(h.c.intent, PlayIntent.paused);
    });

    test(
      'user pause immediately before an Android interruption does not resume',
      () async {
        await make();
        final handler = AndroidMediaHandler();
        final session = _FakeAudioSession();
        final recording = _RecordingControls(handler, session);
        final androidBridge = MediaSessionBridge(
          controls: recording,
          infoOf: (id) async => (await loadTrackInfos(h.db, [id])).firstOrNull,
          artPathOf: (_) => null,
        );
        addTearDown(() async {
          androidBridge.dispose();
          await recording.dispose();
          await session.close();
        });
        androidBridge.attach(h.c);

        await h.play();
        await h.settle();
        await androidBridge.flush();

        // User pauses via notification/headset; interruption starts before the
        // 150 ms coalesced update reaches AndroidMediaControls.
        await handler.pause();
        await pumpEventQueue();
        await h.settle();
        expect(h.c.intent, PlayIntent.paused);

        session.interruption.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await pumpEventQueue();
        await h.settle();
        await androidBridge.flush();

        session.interruption.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await pumpEventQueue();
        await h.settle();
        await androidBridge.flush();

        expect(recording.commandsSeen, isNot(contains(isA<Play>())));
        expect(h.c.intent, PlayIntent.paused);
      },
    );

    test('in-app pause right before interruption stays paused, while a fresh play before interruption resumes', () async {
      await make();
      final handler = AndroidMediaHandler();
      final session = _FakeAudioSession();
      final recording = _RecordingControls(handler, session);
      final androidBridge = MediaSessionBridge(
        controls: recording,
        infoOf: (id) async => (await loadTrackInfos(h.db, [id])).firstOrNull,
        artPathOf: (_) => null,
      );
      addTearDown(() async {
        androidBridge.dispose();
        await recording.dispose();
        await session.close();
      });
      androidBridge.attach(h.c);

      await h.play();
      await h.settle();
      await androidBridge.flush();

      await h.c.pause();
      await h.settle();
      session.interruption.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await pumpEventQueue();
      await h.settle();
      await androidBridge.flush();
      session.interruption.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await pumpEventQueue();
      await h.settle();
      expect(recording.commandsSeen, isNot(contains(isA<Play>())));
      expect(h.c.intent, PlayIntent.paused);

      // Fresh play intent before a new interruption restores resume eligibility
      // even before the coalesced update runs.
      await h.c.play();
      await h.settle();
      session.interruption.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await pumpEventQueue();
      await h.settle();
      expect(h.c.intent, PlayIntent.paused);
      session.interruption.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await pumpEventQueue();
      await h.settle();
      expect(recording.commandsSeen.whereType<Play>(), hasLength(1));
      expect(h.c.intent, PlayIntent.playing);
    });

    for (final (label, send, expectedIntent)
        in <(String, Future<void> Function(AndroidMediaHandler), PlayIntent)>[
          ('Pause', (handler) => handler.pause(), PlayIntent.paused),
          ('PlayPause', (handler) => handler.click(), PlayIntent.paused),
          ('Stop', (handler) => handler.stop(), PlayIntent.stopped),
        ]) {
      test(
        'synchronous $label updates playing state before the controller settles across an interruption',
        () async {
          await make();
          final handler = AndroidMediaHandler();
          final session = _FakeAudioSession();
          final recording = _RecordingControls(handler, session);
          final androidBridge = MediaSessionBridge(
            controls: recording,
            infoOf: (id) async =>
                (await loadTrackInfos(h.db, [id])).firstOrNull,
            artPathOf: (_) => null,
          );
          addTearDown(() async {
            androidBridge.dispose();
            await recording.dispose();
            await session.close();
          });
          androidBridge.attach(h.c);

          await h.play();
          await h.settle();
          await androidBridge.flush();

          // Hold the controller chain so the queued command has not run or
          // published playing=false when the interruption arrives and ends.
          final gate = Completer<void>();
          h.engine.seekGate = gate.future;
          final hold = h.c.seek(Duration.zero);
          await pumpEventQueue();

          await send(handler);
          await pumpEventQueue();
          expect(h.c.intent, PlayIntent.playing);

          session.interruption.add(
            AudioInterruptionEvent(true, AudioInterruptionType.pause),
          );
          await pumpEventQueue();
          session.interruption.add(
            AudioInterruptionEvent(false, AudioInterruptionType.pause),
          );
          await pumpEventQueue();

          gate.complete();
          await hold;
          await h.settle();
          await androidBridge.flush();

          expect(recording.commandsSeen, isNot(contains(isA<Play>())));
          expect(h.c.intent, expectedIntent);
        },
      );
    }
  });

  group('focus gate', () {
    test('grants and denies as the controls say', () async {
      await make();
      expect(await bridge.activate(), isTrue);
      controls.grant = false;
      expect(await bridge.activate(), isFalse);
      await bridge.deactivate();
      expect(controls.log, contains('deactivate'));
    });

    test('no answer within the timeout is a denial', () async {
      await make(focusTimeout: const Duration(milliseconds: 40));
      controls.hang = true;
      expect(await bridge.activate(), isFalse);
    });
  });

  test('cancelPendingResume is forwarded to the controls', () async {
    await make();
    bridge.cancelPendingResume();
    expect(controls.cancelledResumes, 1);
  });

  test(
    'a controls failure on cancelPendingResume is logged, not thrown',
    () async {
      await make();
      final failing = MediaSessionBridge(
        controls: _ThrowingControls(),
        infoOf: (_) async => null,
        artPathOf: (_) => null,
      );
      addTearDown(failing.dispose);
      expect(failing.cancelPendingResume, returnsNormally);
    },
  );

  test('dispose stops following the player', () async {
    await make();
    await h.play();
    await settleAll();
    final before = controls.updates.length;
    bridge.dispose();
    await h.c.next();
    await settleAll();
    expect(controls.updates.length, before);
    bridge.dispose();
  });

  test('the track id of the item is the queue entry id', () async {
    await make();
    await h.play(start: 2);
    await settleAll();
    final entry = h.c.queueState.currentItem!.entryId;
    expect(controls.updates.last.$1!.id, '$entry');
  });

  group('remote art', () {
    late FakeRemoteCovers covers;
    RemoteCoverLoad ask(RemoteTrackInfo remote) =>
        covers.load(remoteCoverOfTrack(remote), urgent: true);

    RemoteCoverFiles files(String name) => RemoteCoverFiles(
      thumbPath: '${dir.path}/$name.thumb.jpg',
      fullPath: '${dir.path}/$name.full.jpg',
    );

    setUp(() => covers = FakeRemoteCovers());
    tearDown(() => covers.close());

    test('no art first, then the local file once the cover is there', () async {
      await make(remoteTracks: 2, remoteArtOf: ask);
      await h.play();
      await settleAll();
      expect(controls.updates.last.$1!.title, 'Shape of You');
      expect(controls.updates.last.$1!.artUri, isNull);
      expect(covers.loads.single.urgent, isTrue);
      covers.loads.single.complete(files('a'));
      await settleAll();
      final art = controls.updates.last.$1!.artUri!;
      expect(art, Uri.file(files('a').fullPath));
      expect(art.scheme, 'file');
      for (final (item, _) in controls.updates) {
        expect(item?.artUri?.scheme ?? 'file', 'file');
      }
    });

    test('reading the same entry again keeps its name and cover', () async {
      await make(remoteTracks: 2, remoteArtOf: ask);
      await h.play();
      await settleAll();
      covers.loads.single.complete(files('a'));
      await settleAll();
      final art = Uri.file(files('a').fullPath);
      expect(controls.updates.last.$1!.artUri, art);

      // Renamed: the new item carries the cover on while it is asked again.
      await h.db.customStatement(
        "UPDATE tracks SET title = 'Renamed' WHERE id = ?",
        [h.tracks.first.value],
      );
      final before = controls.updates.length;
      bridge.tracksChanged();
      await settleAll();
      final after = controls.updates.skip(before).map((u) => u.$1!);
      expect(after.first.title, 'Renamed');
      expect(after.map((i) => i.artUri), everyElement(art));

      // A read that fails leaves what is shown.
      infoFails = true;
      bridge.tracksChanged();
      await settleAll();
      expect(controls.updates.last.$1!.title, 'Renamed');
      expect(controls.updates.last.$1!.artUri, art);
    });

    test('entry A art never shows for entry B', () async {
      await make(remoteTracks: 2, remoteArtOf: ask);
      await h.play();
      await settleAll();
      await h.c.next();
      await settleAll();
      expect(covers.events, ['load 1', 'load 2', 'release 1']);
      // A answers late (as a finished job would), B has none yet.
      covers.loads[0].complete(files('a'));
      await settleAll();
      expect(controls.updates.last.$1!.title, 'Blinding Lights');
      expect(controls.updates.last.$1!.artUri, isNull);
      covers.loads[1].complete(files('b'));
      await settleAll();
      expect(controls.updates.last.$1!.artUri, Uri.file(files('b').fullPath));
    });

    test('a local entry releases the load and shows no remote art', () async {
      await make(remoteTracks: 1, remoteArtOf: ask);
      await h.play();
      await settleAll();
      covers.loads.single.complete(files('a'));
      await settleAll();
      expect(controls.updates.last.$1!.artUri, isNotNull);
      await h.c.next();
      await settleAll();
      expect(covers.held, 0);
      expect(controls.updates.last.$1!.title, 'T0');
      expect(controls.updates.last.$1!.artUri, isNull);
    });

    test('the same entry published again keeps one load', () async {
      await make(remoteTracks: 1, remoteArtOf: ask);
      await h.play();
      await settleAll();
      await h.c.setShuffle(true);
      await settleAll();
      await h.c.setVolume(40);
      await settleAll();
      expect(covers.loads, hasLength(1));
    });

    test('clearing the queue releases the load', () async {
      await make(remoteTracks: 1, remoteArtOf: ask);
      await h.play();
      await settleAll();
      expect(covers.held, 1);
      await h.c.clearQueue();
      await settleAll();
      expect(covers.held, 0);
    });

    test('dispose releases the load', () async {
      await make(remoteTracks: 1, remoteArtOf: ask);
      await h.play();
      await settleAll();
      expect(covers.held, 1);
      bridge.dispose();
      expect(covers.held, 0);
    });

    test('leaving an entry and coming back keeps its art', () async {
      await make(remoteTracks: 2, remoteArtOf: ask);
      await h.play();
      await settleAll();
      covers.loads.single.complete(files('a'));
      await settleAll();
      expect(controls.updates.last.$1!.artUri, isNotNull);
      // The lookup for the next entry is slow; the user goes back meanwhile.
      infoGate = Completer<void>();
      await h.c.next();
      await h.c.previousPressed();
      await h.settle();
      await bridge.flush();
      infoGate!.complete();
      infoGate = null;
      await settleAll();
      expect(controls.updates.last.$1!.title, 'Shape of You');
      expect(controls.updates.last.$1!.artUri, Uri.file(files('a').fullPath));
    });

    test('stop keeps the entry and its art load', () async {
      await make(remoteTracks: 1, remoteArtOf: ask);
      await h.play();
      await settleAll();
      covers.loads.single.complete(files('a'));
      await settleAll();
      await h.c.stop();
      await settleAll();
      expect(covers.held, 1);
      expect(controls.updates.last.$1!.artUri, isNotNull);
    });

    test('a malformed cover key does not hide the remote art', () async {
      await make(
        remoteTracks: 1,
        remoteArtOf: ask,
        prepare: (x) async {
          await x.db.customStatement(
            "UPDATE tracks SET cover_key = '../bad' WHERE status = 'remote'",
          );
        },
      );
      await h.play();
      await settleAll();
      expect(covers.loads, hasLength(1));
      covers.loads.single.complete(files('a'));
      await settleAll();
      expect(controls.updates.last.$1!.artUri, Uri.file(files('a').fullPath));
    });

    test('a bridge without the hook asks nothing and shows no art', () async {
      await make(remoteTracks: 1);
      await h.play();
      await settleAll();
      expect(controls.updates.last.$1!.artUri, isNull);
      expect(covers.loads, isEmpty);
    });

    test('a local cover wins: the remote hook is not asked', () async {
      await make(
        remoteTracks: 1,
        remoteArtOf: ask,
        prepare: (x) async {
          await x.db.customStatement(
            "UPDATE tracks SET cover_key = '$_coverKey'",
          );
        },
      );
      artExists = true;
      await h.play();
      await settleAll();
      expect(covers.loads, isEmpty);
      expect(controls.updates.last.$1!.artUri!.scheme, 'file');
    });

    test('eviction never removes the art the controls hold', () async {
      final tmp = Directory.systemTemp.createTempSync('bridge-lru');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final lru = DiskLru(
        root: Directory('${tmp.path}/online-covers'),
        capBytes: 400,
      );
      final group = coverGroupName('inst-1', null);
      Future<LruHit?> put(String item, int n) async {
        final temp = (await lru.newTempDir(group))!;
        final k = 'ab/${n.toRadixString(16).padLeft(32, '0')}';
        final thumb = File(
          '${temp.path}/${coverRelativePath(k, CoverSize.thumb)}',
        )..createSync(recursive: true);
        thumb.writeAsBytesSync(List.filled(50, 1));
        final full = File(
          '${temp.path}/${coverRelativePath(k, CoverSize.full)}',
        )..createSync(recursive: true);
        full.writeAsBytesSync(List.filled(100, 2));
        return lru.commit(
          group: group,
          item: item,
          coverKey: k,
          thumbSource: thumb.path,
          fullSource: full.path,
        );
      }

      final itemA = remoteCoverItemKey(
        const RemoteCoverRef(
          installId: 'inst-1',
          kind: RemoteCoverKind.track,
          itemId: 'r0',
        ),
      );
      final a = (await put(itemA, 1))!;
      final lruCovers = _LruBackedLoad(lru, itemA, a);
      await make(remoteTracks: 1, remoteArtOf: (_) => lruCovers.load());
      await h.play();
      await settleAll();
      expect(lruCovers.held, isTrue);
      for (var n = 2; n < 8; n++) {
        await put('f$n'.padRight(64, '0'), n);
      }
      expect(File(a.fullPath).existsSync(), isTrue);
      expect(File(a.thumbPath).existsSync(), isTrue);
      await h.c.clearQueue();
      await settleAll();
      expect(lruCovers.held, isFalse);
      await put('f9'.padRight(64, '0'), 9);
      expect(File(a.fullPath).existsSync(), isFalse);
    });
  });
}

/// A saved session: the queue of all tracks, entry 2 current.
Future<void> _saved(Harness h) async {
  final items = await QueueRepository(h.db).replace(h.tracks, 1000);
  await h.settings.write('playback.queue.current_entry', items[2].entryId);
  await h.settings.write('playback.position_ms', 1000);
}

/// A load backed by a real [DiskLru]: holds the item while it is unreleased,
/// like the online cache does.
class _LruBackedLoad {
  _LruBackedLoad(this.lru, this.item, this.hit);

  final DiskLru lru;
  final String item;
  final LruHit hit;
  var held = false;

  RemoteCoverLoad load() {
    lru.hold(item);
    held = true;
    return _Handle(this);
  }
}

class _Handle implements RemoteCoverLoad {
  _Handle(this._owner);

  final _LruBackedLoad _owner;
  var _released = false;

  @override
  Future<RemoteCoverResult> get result async => RemoteCoverFiles(
    thumbPath: _owner.hit.thumbPath,
    fullPath: _owner.hit.fullPath,
  );

  @override
  void release() {
    if (_released) return;
    _released = true;
    _owner.lru.unhold(_owner.item);
    _owner.held = false;
  }
}

class _FakeAudioSession implements AudioSessionPort {
  final interruption = StreamController<AudioInterruptionEvent>.broadcast();
  final noisy = StreamController<void>.broadcast();

  @override
  Future<bool> setActive(bool active) async => true;

  @override
  Stream<AudioInterruptionEvent> get interruptions => interruption.stream;

  @override
  Stream<void> get becomingNoisy => noisy.stream;

  Future<void> close() async {
    await interruption.close();
    await noisy.close();
  }
}

class _RecordingControls extends AndroidMediaControls {
  _RecordingControls(super.handler, super.session);

  final commandsSeen = <MediaCommand>[];

  @override
  Stream<MediaCommand> get commands => super.commands.map((command) {
    commandsSeen.add(command);
    return command;
  });
}
