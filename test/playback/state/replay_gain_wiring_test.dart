import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/replay_gain.dart';
import 'package:hilody/src/playback/state/audio_engine_provider.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';

import '../../database/support/test_db.dart';
import '../../support/memory_settings_store.dart';
import '../support/controller_harness.dart';
import '../support/fake_audio_engine.dart';

void main() {
  late AppDatabase db;
  late MemorySettingsStore store;
  late FakeAudioEngine engine;
  late ProviderContainer container;
  late List<TrackId> tracks;
  var disposed = false;

  setUp(() async {
    db = openTestDb();
    final src = await addSource(db, root: '/music');
    await addMount(db, src, root: '/music');
    tracks = [
      for (var i = 0; i < 2; i++)
        TrackId(await addTrack(db, src, locator: 't$i.mp3')),
    ];
    store = MemorySettingsStore();
    await store.write(replayGainModeSetting.key, ReplayGainMode.track.name);
    engine = FakeAudioEngine();
    disposed = false;
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(store),
        audioEngineFactoryProvider.overrideWithValue(() => engine),
        playbackFocusProvider.overrideWithValue(FakeFocus()),
      ],
    );
  });
  tearDown(() async {
    if (!disposed) container.dispose();
    await pumpEventQueue();
    await db.close();
  });

  test('a new engine gets the wanted options and the sync dies with the '
      'controller', () async {
    final controller = container.read(playerControllerProvider);
    await controller.playTracks(tracks, context: ctx);
    await controller.settled();
    await pumpEventQueue();
    final track = replayGainOptionsFor(
      ReplayGainMode.track,
      replayGainPreampSetting.defaultValue,
      replayGainPreventClippingSetting.defaultValue,
      albumRun: false,
    );
    expect(engine.replayGains, [track]);

    container.dispose();
    disposed = true;
    await pumpEventQueue();
    await store.write(replayGainModeSetting.key, ReplayGainMode.album.name);
    await pumpEventQueue();
    expect(engine.replayGains, [track]);
  });

  test(
    'a new engine gets the equalizer, and a disposed player no more',
    () async {
      final controller = container.read(playerControllerProvider);
      final sync = container.read(equalizerSyncProvider);
      await controller.playTracks(tracks, context: ctx);
      await controller.settled();
      expect(engine.equalizers, [EqualizerState()]);

      final boosted = EqualizerState(enabled: true, gains: [3]);
      sync.preview(boosted);
      expect(engine.equalizers.last, boosted);

      container.invalidate(playerControllerProvider);
      await pumpEventQueue();
      sync.preview(null);
      expect(engine.equalizers, hasLength(2));
    },
  );
}
