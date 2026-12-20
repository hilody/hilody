import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/lyrics/data/reading/reading_prefs_store.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/reading_prefs_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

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

  test('readingPrefsProvider stays loading until override resolves to global defaults', () async {
    final key = (trackId, null);
    final events = <AsyncValue<ReadingPrefs>>[];
    final sub = container.listen(
      readingPrefsProvider(key),
      (_, next) => events.add(next),
      fireImmediately: true,
    );
    addTearDown(sub.close);

    expect(events.first.isLoading, isTrue);
    expect(events.first.hasValue, isFalse);
    expect(container.read(globalReadingPrefsProvider), ReadingPrefs.defaults);
    expect(
      await container.read(trackReadingOverrideProvider(trackId).future),
      TrackReadingOverride.empty,
    );
    expect(
      container.read(readingPrefsProvider(key)).value,
      ReadingPrefs.defaults,
    );
  });

  test(
    'pre-existing disabled override never emits enabled default as first event',
    () async {
      final prefsStore = container.read(readingPrefsStoreProvider);
      final wrote = await prefsStore.setOverride(
        trackId,
        const TrackReadingOverride(enabled: false),
        now: 1000,
      );
      expect(wrote, isTrue);

      final key = (trackId, 'ja');
      final events = <AsyncValue<ReadingPrefs>>[];
      final sub = container.listen(
        readingPrefsProvider(key),
        (_, next) => events.add(next),
        fireImmediately: true,
      );
      addTearDown(sub.close);

      await container.read(trackReadingOverrideProvider(trackId).future);
      await pumpEventQueue();

      expect(events, isNotEmpty);
      expect(events.first.isLoading, isTrue);
      expect(
        events.where((e) => e.hasValue && e.requireValue.enabled),
        isEmpty,
      );
      final resolved = container.read(readingPrefsProvider(key));
      expect(resolved.hasValue, isTrue);
      expect(resolved.requireValue.enabled, isFalse);
    },
  );

  test('read error from override store propagates as AsyncError', () async {
    final failingContainer = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(store),
        readingPrefsStoreProvider.overrideWithValue(
          _FailingReadingPrefsStore(db),
        ),
      ],
    );
    addTearDown(failingContainer.dispose);

    final key = (trackId, 'ja');
    final events = <AsyncValue<ReadingPrefs>>[];
    final sub = failingContainer.listen(
      readingPrefsProvider(key),
      (_, next) => events.add(next),
      fireImmediately: true,
    );
    addTearDown(sub.close);

    await pumpEventQueue();

    final current = failingContainer.read(readingPrefsProvider(key));
    expect(current.hasError, isTrue);
    expect(current.error, isA<StateError>());
    expect(events.where((e) => e.hasValue), isEmpty);
  });

  test(
    'per-track style off with trackLang ja does not disable zh or ko',
    () async {
      final prefsStore = container.read(readingPrefsStoreProvider);
      final wrote = await prefsStore.setOverride(
        trackId,
        const TrackReadingOverride(style: 'off'),
        now: 1000,
      );
      expect(wrote, isTrue);

      final jaKey = (trackId, 'ja');
      final jaSub = container.listen(readingPrefsProvider(jaKey), (_, _) {});
      addTearDown(jaSub.close);

      await container.read(trackReadingOverrideProvider(trackId).future);
      await pumpEventQueue();

      final jaPrefs = container.read(readingPrefsProvider(jaKey)).requireValue;
      expect(jaPrefs.jaStyle, JaReadingStyle.off);
      expect(jaPrefs.isActiveFor(ReadingLang.ja), isFalse);
      expect(jaPrefs.zhStyle, ZhReadingStyle.pinyinUnder);
      expect(jaPrefs.isActiveFor(ReadingLang.zh), isTrue);
      expect(jaPrefs.koStyle, KoReadingStyle.romaja);
      expect(jaPrefs.isActiveFor(ReadingLang.ko), isTrue);
    },
  );

  test('global setting updates flow into globalReadingPrefsProvider and readingPrefsProvider', () async {
    final key = (trackId, 'ja');
    final sub = container.listen(readingPrefsProvider(key), (_, _) {});
    addTearDown(sub.close);

    await container.read(trackReadingOverrideProvider(trackId).future);
    await container
        .read(readingJaStyleProvider.notifier)
        .set(JaReadingStyle.furiganaOnly);
    await container.read(readingSizeProvider.notifier).set(ReadingSize.large);

    final prefs = container.read(readingPrefsProvider(key)).requireValue;
    expect(prefs.jaStyle, JaReadingStyle.furiganaOnly);
    expect(prefs.size, ReadingSize.large);
    expect(prefs.zhStyle, ZhReadingStyle.pinyinUnder);
  });

  test('per-track overrides in track_reading_prefs overlay global settings and reset when cleared', () async {
    final key = (trackId, 'ja');
    final sub = container.listen(readingPrefsProvider(key), (_, _) {});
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
    final overridden = container.read(readingPrefsProvider(key)).requireValue;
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
      container.read(readingPrefsProvider(key)).requireValue,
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

class _FailingReadingPrefsStore extends ReadingPrefsStore {
  _FailingReadingPrefsStore(super.db);

  @override
  Stream<TrackReadingOverride> watch(TrackId id) =>
      Stream<TrackReadingOverride>.error(StateError('simulated db failure'));
}
