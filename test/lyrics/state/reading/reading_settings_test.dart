import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

import '../../../support/memory_settings_store.dart';

void main() {
  late MemorySettingsStore store;
  late ProviderContainer c;

  setUp(() {
    store = MemorySettingsStore();
    c = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(store)],
    );
  });
  tearDown(() => c.dispose());

  test('defaults match mockup 00 §2', () {
    expect(c.read(readingEnabledProvider), isTrue);
    expect(c.read(readingJaStyleProvider), JaReadingStyle.furiganaAndRomaji);
    expect(c.read(readingZhStyleProvider), ZhReadingStyle.pinyinUnder);
    expect(c.read(readingKoStyleProvider), KoReadingStyle.romaja);
    expect(c.read(readingSizeProvider), ReadingSize.medium);
    expect(c.read(readingSourceProvider), ReadingSourceMode.auto);
    expect(c.read(readingJaDictPromptDismissedProvider), isFalse);
    expect(c.read(readingZhDictPromptDismissedProvider), isFalse);
  });

  test('setting keys follow lyrics.reading.<snake_case> convention', () {
    expect(readingEnabledSetting.key, 'lyrics.reading.enabled');
    expect(readingJaStyleSetting.key, 'lyrics.reading.ja_style');
    expect(readingZhStyleSetting.key, 'lyrics.reading.zh_style');
    expect(readingKoStyleSetting.key, 'lyrics.reading.ko_style');
    expect(readingSizeSetting.key, 'lyrics.reading.size');
    expect(readingSourceSetting.key, 'lyrics.reading.source');
    expect(
      readingJaDictPromptDismissedSetting.key,
      'lyrics.reading.dict_prompt_dismissed_ja',
    );
    expect(
      readingZhDictPromptDismissedSetting.key,
      'lyrics.reading.dict_prompt_dismissed_zh',
    );
    expect(
      readingDictPromptDismissedSettingFor(ReadingLang.ja),
      same(readingJaDictPromptDismissedSetting),
    );
    expect(
      readingDictPromptDismissedSettingFor(ReadingLang.zh),
      same(readingZhDictPromptDismissedSetting),
    );
    expect(readingDictPromptDismissedSettingFor(ReadingLang.ko), isNull);
  });

  test('unknown or mistyped stored values fall back to defaults', () async {
    await store.write('lyrics.reading.enabled', 'yes');
    await store.write('lyrics.reading.ja_style', 'kana');
    await store.write('lyrics.reading.zh_style', 42);
    await store.write('lyrics.reading.ko_style', 'hangul');
    await store.write('lyrics.reading.size', 'huge');
    await store.write('lyrics.reading.source', 'cloud');
    await store.write('lyrics.reading.dict_prompt_dismissed_ja', 1);
    await store.write('lyrics.reading.dict_prompt_dismissed_zh', 'true');

    expect(c.read(readingEnabledProvider), isTrue);
    expect(c.read(readingJaStyleProvider), JaReadingStyle.furiganaAndRomaji);
    expect(c.read(readingZhStyleProvider), ZhReadingStyle.pinyinUnder);
    expect(c.read(readingKoStyleProvider), KoReadingStyle.romaja);
    expect(c.read(readingSizeProvider), ReadingSize.medium);
    expect(c.read(readingSourceProvider), ReadingSourceMode.auto);
    expect(c.read(readingJaDictPromptDismissedProvider), isFalse);
    expect(c.read(readingZhDictPromptDismissedProvider), isFalse);
  });

  test('values write to store and round trip across containers', () async {
    await c.read(readingEnabledProvider.notifier).set(false);
    await c
        .read(readingJaStyleProvider.notifier)
        .set(JaReadingStyle.furiganaOnly);
    await c
        .read(readingZhStyleProvider.notifier)
        .set(ZhReadingStyle.pinyinBoth);
    await c.read(readingKoStyleProvider.notifier).set(KoReadingStyle.off);
    await c.read(readingSizeProvider.notifier).set(ReadingSize.large);
    await c
        .read(readingSourceProvider.notifier)
        .set(ReadingSourceMode.onDeviceOnly);
    await c.read(readingJaDictPromptDismissedProvider.notifier).set(true);
    await c.read(readingZhDictPromptDismissedProvider.notifier).set(true);

    expect(store.read('lyrics.reading.enabled'), isFalse);
    expect(store.read('lyrics.reading.ja_style'), 'furiganaOnly');
    expect(store.read('lyrics.reading.zh_style'), 'pinyinBoth');
    expect(store.read('lyrics.reading.ko_style'), 'off');
    expect(store.read('lyrics.reading.size'), 'large');
    expect(store.read('lyrics.reading.source'), 'onDeviceOnly');
    expect(store.read('lyrics.reading.dict_prompt_dismissed_ja'), isTrue);
    expect(store.read('lyrics.reading.dict_prompt_dismissed_zh'), isTrue);

    final reopened = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(store)],
    );
    addTearDown(reopened.dispose);

    expect(reopened.read(readingEnabledProvider), isFalse);
    expect(reopened.read(readingJaStyleProvider), JaReadingStyle.furiganaOnly);
    expect(reopened.read(readingZhStyleProvider), ZhReadingStyle.pinyinBoth);
    expect(reopened.read(readingKoStyleProvider), KoReadingStyle.off);
    expect(reopened.read(readingSizeProvider), ReadingSize.large);
    expect(
      reopened.read(readingSourceProvider),
      ReadingSourceMode.onDeviceOnly,
    );
    expect(reopened.read(readingJaDictPromptDismissedProvider), isTrue);
    expect(reopened.read(readingZhDictPromptDismissedProvider), isTrue);
  });
}
