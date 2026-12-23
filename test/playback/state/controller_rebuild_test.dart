import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/media/domain/remote_covers.dart'
    show RemoteCoverNone;
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/media_controls.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/data/play_log_writer.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/queue_edit.dart';
import 'package:hilody/src/playback/domain/queue_state.dart';
import 'package:hilody/src/playback/state/audio_engine_provider.dart';
import 'package:hilody/src/playback/state/media_session_bridge.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';

import '../../database/support/test_db.dart';
import '../../support/memory_settings_store.dart';
import '../support/controller_harness.dart';
import '../support/fake_audio_engine.dart';

class _GatedQueueRepository extends QueueRepository {
  _GatedQueueRepository(super.db);

  Future<void>? applyGate;
  Future<void>? replaceGate;

  @override
  Future<QueueEdit> apply(QueueEdit edit, int now) async {
    await applyGate;
    return super.apply(edit, now);
  }

  @override
  Future<List<QueueItem>> replace(
    List<TrackId> trackIds,
    int now, {
    List<int>? shuffleOrder,
  }) async {
    await replaceGate;
    return super.replace(trackIds, now, shuffleOrder: shuffleOrder);
  }
}

class _Controls implements MediaControls {
  @override
  Stream<MediaCommand> get commands => const Stream.empty();

  @override
  void updatePosition(Duration position) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpyBridge extends MediaSessionBridge {
  _SpyBridge()
    : super(
        controls: _Controls(),
        infoOf: (_) async => null,
        artPathOf: (_) => null,
      );

  int reads = 0;

  @override
  void tracksChanged() => reads++;
}

void main() {
  late AppDatabase db;
  late List<TrackId> tracks;
  late FakeAudioEngine engine;
  late ProviderContainer container;
  late FakeFocus focusA;

  List<Override> overrides(FakeFocus focus) => [
    appDatabaseProvider.overrideWithValue(db),
    settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
    audioEngineFactoryProvider.overrideWithValue(() => engine),
    playbackFocusProvider.overrideWithValue(focus),
  ];

  setUp(() async {
    db = openTestDb();
    final src = await addSource(db, root: '/music');
    await addMount(db, src, root: '/music');
    tracks = [
      for (var i = 0; i < 4; i++)
        TrackId(await addTrack(db, src, locator: 't$i.mp3')),
    ];
    engine = FakeAudioEngine();
    focusA = FakeFocus();
    container = ProviderContainer(overrides: overrides(focusA));
  });
  tearDown(() async {
    container.dispose();
    await pumpEventQueue();
    await db.close();
  });

  test('a track change reaches the system controls', () async {
    final spy = _SpyBridge();
    final c = ProviderContainer(
      overrides: [
        ...overrides(focusA),
        mediaSessionBridgeProvider.overrideWithValue(spy),
      ],
    );
    addTearDown(c.dispose);
    // Watched, as the app does: an unwatched provider pauses its listeners.
    c.listen(playerControllerProvider, (_, _) {});
    await pumpEventQueue();
    db.notifyUpdates({const TableUpdate('tracks')});
    await pumpEventQueue();
    expect(spy.reads, 1);
  });

  test('the controller survives a change of the focus provider', () async {
    final first = container.read(playerControllerProvider);
    await first.playTracks(tracks, startIndex: 1, context: ctx);
    await first.settled();
    expect(focusA.activations, 1);
    expect(engine.disposed, isFalse);

    final focusB = FakeFocus();
    container.updateOverrides(overrides(focusB));

    final second = container.read(playerControllerProvider);
    expect(second, same(first));
    expect(engine.disposed, isFalse, reason: 'the engine was not dropped');
    expect(second.queueState.length, 4);
    expect(second.queueState.current, 1);
    expect(second.intent, PlayIntent.playing);

    // The next play asks the new focus provider.
    await second.pause();
    await second.play();
    await second.settled();
    expect(focusB.activations, 1);
    expect(focusA.activations, 1);
  });

  test('a rebuilt media bridge is attached to the same controller', () async {
    final controller = container.read(playerControllerProvider);
    await controller.playTracks(tracks, context: ctx);
    await controller.settled();
    final oldBridge = container.read(mediaSessionBridgeProvider);

    container.invalidate(mediaSessionBridgeProvider);
    final newBridge = container.read(mediaSessionBridgeProvider);
    expect(newBridge, isNot(same(oldBridge)));
    expect(container.read(playerControllerProvider), same(controller));
    expect(engine.disposed, isFalse);
    expect(controller.queueState.length, 4);
    expect(newBridge, isA<MediaSessionBridge>());
  });

  test('the controller is disposed with its provider', () async {
    final controller = container.read(playerControllerProvider);
    await controller.playTracks(tracks, context: ctx);
    await controller.settled();
    container.dispose();
    await pumpEventQueue();
    expect(engine.disposed, isTrue);
  });

  test('a hung engine load does not block dispose and its late return writes nothing', () async {
    late SpyListenRecorder spyListens;
    final h = await Harness.create(
      makeListens: (h) {
        spyListens = SpyListenRecorder(
          writer: PlayLogWriter(h.db),
          deviceId: () => 'test-device',
          wallClock: () => h.now,
          monotonic: () => h.mono,
        );
        return spyListens;
      },
    );
    final loadGate = Completer<void>();
    addTearDown(() async {
      if (!loadGate.isCompleted) loadGate.complete();
      await h.close();
    });

    h.engine.loadGate = loadGate.future;
    await h.play();
    await pumpEventQueue();
    expect(h.engine.loads, hasLength(1));

    final closedStreams = <String>{};
    final subs = [
      h.c.nowPlaying.listen((_) {}, onDone: () => closedStreams.add('now')),
      h.c.openedPlaying.listen(
        (_) {},
        onDone: () => closedStreams.add('opened'),
      ),
      h.c.queueView.listen((_) {}, onDone: () => closedStreams.add('view')),
      h.c.position.listen((_) {}, onDone: () => closedStreams.add('pos')),
      h.c.transport.listen(
        (_) {},
        onDone: () => closedStreams.add('transport'),
      ),
      h.c.loading.listen((_) {}, onDone: () => closedStreams.add('loading')),
      h.c.seeks.listen((_) {}, onDone: () => closedStreams.add('seeks')),
      h.c.notices.listen((_) {}, onDone: () => closedStreams.add('notices')),
      h.c.queueReplaced.listen(
        (_) {},
        onDone: () => closedStreams.add('replaced'),
      ),
      h.c.trackEnds.listen((_) {}, onDone: () => closedStreams.add('ends')),
    ];
    addTearDown(() async {
      for (final s in subs) {
        await s.cancel();
      }
    });

    Object? removeError;
    final removed = h.c.remove({h.c.queueState.items.first.entryId});
    unawaited(
      removed.then<void>((_) {}, onError: (Object e) => removeError = e),
    );
    var dCompleted = false;
    final d = h.c.dispose().then((_) => dCompleted = true);
    await pumpEventQueue();
    expect(dCompleted, isFalse);

    h.failureTicker.fireFor(const Duration(seconds: 5));
    await pumpEventQueue();
    expect(dCompleted, isTrue);
    await d;
    expect(h.engine.disposed, isTrue);
    expect(closedStreams, {
      'now',
      'opened',
      'view',
      'pos',
      'transport',
      'loading',
      'seeks',
      'notices',
      'replaced',
      'ends',
    });

    final repo = QueueRepository(h.db);
    final rowsBefore = await repo.load(shuffled: false);
    final changed = <String>[];
    final settingsSub = h.settings.changes.listen(changed.add);
    addTearDown(settingsSub.cancel);
    final observeBefore = spyListens.observeCalls;
    final commandsBefore = h.engine.commands.length;

    loadGate.complete();
    await pumpEventQueue();
    expect(removeError, isA<StateError>());
    expect(await repo.load(shuffled: false), rowsBefore);
    expect(changed, isEmpty);
    expect(spyListens.observeCalls, observeBefore);
    expect(h.engine.commands.length, commandsBefore);
  });

  test('provider callbacks after container dispose return safe defaults without throwing', () async {
    final liveFocusProvider = Provider<LiveFocus>(LiveFocus.new);
    final liveFocus = container.read(liveFocusProvider);
    final lockedIds = container.read(startLockedIdsProvider);
    final bridge = container.read(mediaSessionBridgeProvider);

    container.dispose();
    await pumpEventQueue();

    expect(await liveFocus.activate(), isFalse);
    await expectLater(liveFocus.deactivate(), completes);
    expect(await lockedIds(), isEmpty);
    expect(await bridge.infoOf(tracks.first), isNull);
    expect(bridge.artPathOf('abc'), isNull);
    final load = bridge.remoteArtOf!(
      const RemoteTrackInfo(sourceId: 1, installId: 'inst-1', locator: 'r0'),
    );
    expect(await load.result, isA<RemoteCoverNone>());
    load.release();
  });

  test('an abandoned dispose during a fade-out pause inside seek writes no settings and sends no engine commands', () async {
    final h = await Harness.create();
    final pauseGate = Completer<void>();
    addTearDown(() async {
      if (!pauseGate.isCompleted) pauseGate.complete();
      await h.close();
    });

    await writeSetting(h.settings, fadeOutMsSetting, 500);
    await h.play();
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
    await h.settle();

    await h.c.pause();
    await h.settle();
    expect(h.ticker.active, 1, reason: 'pause entered fade-out ramp');

    h.engine.pauseGate = pauseGate.future;
    Object? seekError;
    final seeking = h.c.seek(const Duration(seconds: 45));
    unawaited(seeking.then<void>((_) {}, onError: (Object e) => seekError = e));
    await pumpEventQueue();
    expect(h.engine.commands, contains('pause'));

    final d = h.c.dispose();
    await pumpEventQueue();
    h.failureTicker.fireFor(const Duration(seconds: 5));
    await d;
    expect(h.engine.disposed, isTrue);
    expect(h.c.restoring, isTrue);

    final changed = <String>[];
    final settingsSub = h.settings.changes.listen(changed.add);
    addTearDown(settingsSub.cancel);
    final commandsBefore = h.engine.commands.length;
    final loadsBefore = h.engine.loads.length;
    final noticesBefore = h.notices.length;

    pauseGate.complete();
    await pumpEventQueue();

    expect(changed, isEmpty);
    expect(h.engine.commands.length, commandsBefore);
    expect(h.engine.loads.length, loadsBefore);
    expect(h.notices.length, noticesBefore);
    expect(h.c.restoring, isTrue);
    expect(seekError, isA<StateError>());
  });

  for (final granted in [true, false]) {
    test(
      'an abandoned dispose while awaiting focus ($granted) sends no engine load, notices or settings',
      () async {
        final h = await Harness.create(
          focusTimeout: const Duration(minutes: 5),
        );
        final focusGate = Completer<bool>();
        addTearDown(() async {
          if (!focusGate.isCompleted) focusGate.complete(false);
          await h.close();
        });

        h.focus.gate = focusGate.future;
        await h.play();
        await pumpEventQueue();
        expect(h.focus.activations, 1);
        expect(h.engine.loads, isEmpty);

        final d = h.c.dispose();
        await pumpEventQueue();
        h.failureTicker.fireFor(const Duration(seconds: 5));
        await d;
        expect(h.engine.disposed, isTrue);

        final changed = <String>[];
        final settingsSub = h.settings.changes.listen(changed.add);
        addTearDown(settingsSub.cancel);
        final commandsBefore = h.engine.commands.length;
        final loadsBefore = h.engine.loads.length;
        final noticesBefore = h.notices.length;

        focusGate.complete(granted);
        await pumpEventQueue();

        expect(h.engine.commands.length, commandsBefore);
        expect(h.engine.loads.length, loadsBefore);
        expect(h.notices.length, noticesBefore);
        expect(changed, isEmpty);
      },
    );
  }

  test('an abandoned dispose during a queue edit writes no settings and rejects the command', () async {
    late _GatedQueueRepository repo;
    final h = await Harness.create(
      makeRepo: (db) => repo = _GatedQueueRepository(db),
    );
    final applyGate = Completer<void>();
    addTearDown(() async {
      if (!applyGate.isCompleted) applyGate.complete();
      await h.close();
    });

    await h.play();
    await h.settle();

    repo.applyGate = applyGate.future;
    Object? shuffleError;
    final shuffling = h.c.setShuffle(true);
    unawaited(
      shuffling.then<void>((_) {}, onError: (Object e) => shuffleError = e),
    );
    await pumpEventQueue();

    final d = h.c.dispose();
    await pumpEventQueue();
    h.failureTicker.fireFor(const Duration(seconds: 5));
    await d;

    final changed = <String>[];
    final settingsSub = h.settings.changes.listen(changed.add);
    addTearDown(settingsSub.cancel);

    applyGate.complete();
    await pumpEventQueue();

    expect(changed, isEmpty);
    expect(shuffleError, isA<StateError>());
  });

  test('an abandoned dispose during an in-flight engine seek freezes persistence and writes no position', () async {
    final h = await Harness.create();
    final seekGate = Completer<void>();
    addTearDown(() async {
      if (!seekGate.isCompleted) seekGate.complete();
      await h.close();
    });

    await h.play();
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
    await h.settle();
    expect(h.c.restoring, isFalse);

    h.engine.seekGate = seekGate.future;
    Object? seekError;
    final seeking = h.c.seek(const Duration(seconds: 45));
    unawaited(seeking.then<void>((_) {}, onError: (Object e) => seekError = e));
    await pumpEventQueue();

    final d = h.c.dispose();
    await pumpEventQueue();
    h.failureTicker.fireFor(const Duration(seconds: 5));
    await d;
    expect(h.c.restoring, isTrue);

    final changed = <String>[];
    final settingsSub = h.settings.changes.listen(changed.add);
    addTearDown(settingsSub.cancel);

    seekGate.complete();
    await pumpEventQueue();

    expect(changed, isEmpty);
    expect(seekError, isA<StateError>());
  });

  test('a position tick while dispose drains does not reopen the listen or emit position', () async {
    late SpyListenRecorder spyListens;
    final h = await Harness.create(
      makeListens: (h) {
        spyListens = SpyListenRecorder(
          writer: PlayLogWriter(h.db),
          deviceId: () => 'test-device',
          wallClock: () => h.now,
          monotonic: () => h.mono,
        );
        return spyListens;
      },
    );
    final volumeGate = Completer<void>();
    addTearDown(() async {
      if (!volumeGate.isCompleted) volumeGate.complete();
      await h.close();
    });

    await h.play();
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
    await h.settle();

    h.engine.volumeGate = volumeGate.future;
    final volFuture = h.c.setVolume(50);
    unawaited(volFuture.then<void>((_) {}, onError: (Object _) {}));
    await pumpEventQueue();

    final positions = <PlaybackPosition>[];
    final posSub = h.c.position.listen(positions.add);
    addTearDown(posSub.cancel);
    final changed = <String>[];
    final settingsSub = h.settings.changes.listen(changed.add);
    addTearDown(settingsSub.cancel);
    await pumpEventQueue();

    final d = h.c.dispose();
    await pumpEventQueue();
    expect(spyListens.observed.last, isNull);
    final obsBefore = spyListens.observed.length;
    final posBefore = positions.length;
    changed.clear();

    h.engine.tickPosition(const Duration(seconds: 20));
    await pumpEventQueue();

    expect(spyListens.observed.length, obsBefore);
    expect(positions.length, posBefore);
    expect(changed, isEmpty);

    volumeGate.complete();
    await d;
    expect(spyListens.observed.length, obsBefore);
  });
}
