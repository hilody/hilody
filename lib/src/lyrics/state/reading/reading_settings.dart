import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../text/domain/romanizer.dart';
import '../../domain/reading/reading_prefs.dart';

Setting<T> _enumSetting<T extends Enum>(
  String key,
  List<T> values,
  T fallback,
) => Setting<T>(
  key,
  fallback,
  decode: (json) => enumByName(values, json),
  encode: (v) => v.name,
);

Setting<bool> _boolSetting(String key, bool fallback) => Setting<bool>(
  key,
  fallback,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('not a bool: $json');
  },
  encode: (v) => v,
);

/// Show transliterations (Romaji, Pinyin, Furigana) on lyrics (mockup 00 §2).
final Setting<bool> readingEnabledSetting = _boolSetting(
  'lyrics.reading.enabled',
  ReadingPrefs.defaults.enabled,
);

/// Japanese transliteration style for every song (mockup 00 §2).
final Setting<JaReadingStyle> readingJaStyleSetting = _enumSetting(
  'lyrics.reading.ja_style',
  JaReadingStyle.values,
  ReadingPrefs.defaults.jaStyle,
);

/// Chinese transliteration style for every song (mockup 00 §2).
final Setting<ZhReadingStyle> readingZhStyleSetting = _enumSetting(
  'lyrics.reading.zh_style',
  ZhReadingStyle.values,
  ReadingPrefs.defaults.zhStyle,
);

/// Korean transliteration style for every song (mockup 00 §2).
final Setting<KoReadingStyle> readingKoStyleSetting = _enumSetting(
  'lyrics.reading.ko_style',
  KoReadingStyle.values,
  ReadingPrefs.defaults.koStyle,
);

/// Transliteration font size scale (mockup 00 §2).
final Setting<ReadingSize> readingSizeSetting = _enumSetting(
  'lyrics.reading.size',
  ReadingSize.values,
  ReadingPrefs.defaults.size,
);

/// Transliteration source preference (mockup 00 §2).
final Setting<ReadingSourceMode> readingSourceSetting = _enumSetting(
  'lyrics.reading.source',
  ReadingSourceMode.values,
  ReadingPrefs.defaults.source,
);

/// The AI plugin for every song; null = none chosen.
final Setting<AiPluginChoice?> readingAiPluginSetting =
    Setting<AiPluginChoice?>(
      'lyrics.reading.ai_plugin',
      null,
      decode: (json) => switch (json) {
        null => null,
        {'id': final String id, 'installedAt': final int at} => (
          installId: id,
          installedAt: at,
        ),
        _ => throw FormatException('not a plugin choice: $json'),
      },
      encode: (v) =>
          v == null ? null : {'id': v.installId, 'installedAt': v.installedAt},
    );

/// Whether the user dismissed the one-time Japanese dictionary download notice.
final Setting<bool> readingJaDictPromptDismissedSetting = _boolSetting(
  'lyrics.reading.dict_prompt_dismissed_ja',
  false,
);

/// Whether the user dismissed the one-time Chinese dictionary download notice.
final Setting<bool> readingZhDictPromptDismissedSetting = _boolSetting(
  'lyrics.reading.dict_prompt_dismissed_zh',
  false,
);

/// Returns the one-time dictionary prompt dismissal setting for [lang], or
/// `null` for languages that need no dictionary ([ReadingLang.ko]).
Setting<bool>? readingDictPromptDismissedSettingFor(ReadingLang lang) =>
    switch (lang) {
      ReadingLang.ja => readingJaDictPromptDismissedSetting,
      ReadingLang.zh => readingZhDictPromptDismissedSetting,
      ReadingLang.ko => null,
    };

final readingEnabledProvider = settingNotifierProvider(readingEnabledSetting);
final readingJaStyleProvider = settingNotifierProvider(readingJaStyleSetting);
final readingZhStyleProvider = settingNotifierProvider(readingZhStyleSetting);
final readingKoStyleProvider = settingNotifierProvider(readingKoStyleSetting);
final readingSizeProvider = settingNotifierProvider(readingSizeSetting);
final readingSourceProvider = settingNotifierProvider(readingSourceSetting);
final readingAiPluginProvider = settingNotifierProvider(readingAiPluginSetting);
final readingJaDictPromptDismissedProvider = settingNotifierProvider(
  readingJaDictPromptDismissedSetting,
);
final readingZhDictPromptDismissedProvider = settingNotifierProvider(
  readingZhDictPromptDismissedSetting,
);
