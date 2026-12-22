import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../text/domain/dict_status.dart';
import '../../../text/domain/romanizer.dart';
import '../../domain/reading/reading_prefs.dart';

/// Names and choices of the transliteration options, shared by Settings ›
/// Lyrics › Transliteration and the "Dịch lời" modal.
String readingLangName(AppLocalizations l, ReadingLang lang) => switch (lang) {
  ReadingLang.ja => l.lyricsLangJa,
  ReadingLang.zh => l.lyricsReadingChinese,
  ReadingLang.ko => l.lyricsLangKo,
};

/// Every style of [lang], in picker order.
List<Enum> readingStyles(ReadingLang lang) => switch (lang) {
  ReadingLang.ja => JaReadingStyle.values,
  ReadingLang.zh => ZhReadingStyle.values,
  ReadingLang.ko => KoReadingStyle.values,
};

/// The style [prefs] uses for [lang].
Enum readingStyleOf(ReadingPrefs prefs, ReadingLang lang) => switch (lang) {
  ReadingLang.ja => prefs.jaStyle,
  ReadingLang.zh => prefs.zhStyle,
  ReadingLang.ko => prefs.koStyle,
};

/// The "no transliteration" value of each language; the modal's switch does
/// that, so its style page leaves them out.
const Set<Enum> offReadingStyles = {
  JaReadingStyle.off,
  ZhReadingStyle.off,
  KoReadingStyle.off,
};

/// [style] is a value of one of the three style enums.
String readingStyleName(AppLocalizations l, Enum style) => switch (style) {
  final JaReadingStyle ja => switch (ja) {
    JaReadingStyle.furiganaAndRomaji => l.lyricsReadingBoth,
    JaReadingStyle.furiganaOnly => l.lyricsReadingFurigana,
    JaReadingStyle.romajiOnly => l.lyricsReadingRomaji,
    JaReadingStyle.off => l.lyricsReadingNone,
  },
  final ZhReadingStyle zh => switch (zh) {
    ZhReadingStyle.pinyinUnder => l.lyricsReadingPinyinUnder,
    ZhReadingStyle.pinyinAbove => l.lyricsReadingPinyinAbove,
    ZhReadingStyle.pinyinBoth => l.lyricsReadingPinyinBoth,
    ZhReadingStyle.off => l.lyricsReadingNone,
  },
  final KoReadingStyle ko => switch (ko) {
    KoReadingStyle.romaja => l.lyricsReadingRomaja,
    KoReadingStyle.off => l.lyricsReadingNone,
  },
  _ => throw ArgumentError.value(style, 'style', 'not a reading style'),
};

/// The shorter name on the style button of "Dịch lời".
String readingStyleButtonName(AppLocalizations l, Enum style) =>
    switch (style) {
      JaReadingStyle.furiganaAndRomaji => l.lyricsTranslatePhoneticBothShort,
      JaReadingStyle.furiganaOnly => l.lyricsTranslatePhoneticFuriganaShort,
      JaReadingStyle.romajiOnly => l.lyricsTranslatePhoneticRomajiShort,
      ZhReadingStyle.pinyinBoth => l.lyricsTranslatePhoneticPinyinBothShort,
      _ => readingStyleName(l, style),
    };

String readingSourceName(AppLocalizations l, ReadingSourceMode mode) =>
    switch (mode) {
      ReadingSourceMode.auto => l.lyricsReadingAuto,
      ReadingSourceMode.onDeviceOnly => l.lyricsReadingLocal,
      ReadingSourceMode.aiPlugin => l.lyricsReadingAi,
    };

/// The name on the source row of "Dịch lời" and in its "default: …".
String readingSourceShortName(AppLocalizations l, ReadingSourceMode mode) =>
    mode == ReadingSourceMode.onDeviceOnly
    ? l.lyricsTranslatePhoneticOnDevice
    : readingSourceName(l, mode);

String readingSourceDescription(AppLocalizations l, ReadingSourceMode mode) =>
    switch (mode) {
      ReadingSourceMode.auto => l.lyricsReadingAutoDesc,
      ReadingSourceMode.onDeviceOnly => l.lyricsReadingLocalDesc,
      ReadingSourceMode.aiPlugin => l.appComingSoon,
    };

/// The AI plugin source cannot be chosen yet.
bool readingSourceAvailable(ReadingSourceMode mode) =>
    mode != ReadingSourceMode.aiPlugin;

IconData readingSourceIcon(ReadingSourceMode mode) =>
    mode == ReadingSourceMode.onDeviceOnly ? KIcons.phone : KIcons.extension;

/// "Downloading…" with the percentage once it is known.
String readingDictBusyLabel(AppLocalizations l, double? progress) =>
    progress == null || !progress.isFinite
    ? l.lyricsReadingDictBusy
    : '${l.lyricsReadingDictBusy} ${l.settingsPercent((100 * progress).round())}';

String readingDictErrorLabel(AppLocalizations l, DictErrorKind kind) =>
    kind == DictErrorKind.network
    ? l.lyricsReadingDictNetworkError
    : l.lyricsReadingDictError;
