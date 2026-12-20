import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';

void main() {
  late AppDatabase db;
  late MemorySettingsStore store;
  late ProviderContainer container;
  late TrackId trackId;

  setUp(() async {
    db = openTestDb();
    store = MemorySettingsStore();
    final source = await addSource(db);
    final rawTrackId = await addTrack(db, source, locator: 'song.flac');
    trackId = TrackId(rawTrackId);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(store),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test(
    'readingPrefsProvider starts with global defaults when no track row exists',
    () async {
      final sub = container.listen(readingPrefsProvider(trackId), (_, _) {});
      addTearDown(sub.close);

      expect(container.read(globalReadingPrefsProvider), ReadingPrefs.defaults);
      expect(
        await container.read(trackReadingOverrideProvider(trackId).future),
        TrackReadingOverride.empty,
      );
      expect(
        container.read(readingPrefsProvider(trackId)),
        ReadingPrefs.defaults,
      );
    },
  );

  test('global setting updates flow into globalReadingPrefsProvider and readingPrefsProvider', () async {
    final sub = container.listen(readingPrefsProvider(trackId), (_, _) {});
    addTearDown(sub.close);

    await container
        .read(readingJaStyleProvider.notifier)
        .set(JaReadingStyle.furiganaOnly);
    await container.read(readingSizeProvider.notifier).set(ReadingSize.large);

    final prefs = container.read(readingPrefsProvider(trackId));
    expect(prefs.jaStyle, JaReadingStyle.furiganaOnly);
    expect(prefs.size, ReadingSize.large);
    expect(prefs.zhStyle, ZhReadingStyle.pinyinUnder);
  });

  test('per-track overrides in track_reading_prefs overlay global settings and reset when cleared', () async {
    final sub = container.listen(readingPrefsProvider(trackId), (_, _) {});
    addTearDown(sub.close);

    final prefsStore = container.read(readingPrefsStoreProvider);
    final wrote = await prefsStore.setOverride(
      trackId,
      const TrackReadingOverride(
        enabled: false,
        style: 'romajiOnly',
        source: ReadingSourceMode.onDeviceOnly,
      ),
      now: 1000,
    );
    expect(wrote, isTrue);

    await pumpEventQueue();
    final overridden = container.read(readingPrefsProvider(trackId));
    expect(overridden.enabled, isFalse);
    expect(overridden.jaStyle, JaReadingStyle.romajiOnly);
    expect(overridden.source, ReadingSourceMode.onDeviceOnly);
    expect(overridden.size, ReadingSize.medium);

    // Clearing the override deletes the row and falls back to global settings.
    final cleared = await prefsStore.setOverride(
      trackId,
      TrackReadingOverride.empty,
      now: 2000,
    );
    expect(cleared, isTrue);
    await pumpEventQueue();

    expect(await db.select(db.trackReadingPrefs).get(), isEmpty);
    expect(
      container.read(readingPrefsProvider(trackId)),
      ReadingPrefs.defaults,
    );
  });

  test('store rejects invalid style names and missing track ids', () async {
    final prefsStore = container.read(readingPrefsStoreProvider);
    await expectLater(
      () => prefsStore.setOverride(
        trackId,
        const TrackReadingOverride(style: 'unknownStyle'),
        now: 1,
      ),
      throwsArgumentError,
    );

    final ok = await prefsStore.setOverride(
      const TrackId(999999),
      const TrackReadingOverride(enabled: true),
      now: 1,
    );
    expect(ok, isFalse);
  });
}
