import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/reading/reading_prefs.dart';
import '../../../../lyrics/state/reading/lyrics_reading_provider.dart';
import '../../../../lyrics/state/reading/reading_settings.dart';
import '../../settings_routes.dart';
import '../data/stored_data_row.dart';
import '../settings_scaffold.dart';
import 'lyrics_choice_row.dart';
import 'reading_dictionary_section.dart';

String readingSourceName(AppLocalizations l, ReadingSourceMode mode) =>
    switch (mode) {
      ReadingSourceMode.auto => l.lyricsReadingAuto,
      ReadingSourceMode.onDeviceOnly => l.lyricsReadingLocal,
      ReadingSourceMode.aiPlugin => l.lyricsReadingAi,
    };

class ReadingSettingsPage extends ConsumerWidget {
  const ReadingSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final enabled = ref.watch(readingEnabledProvider);
    return SettingsScaffold(
      title: l.lyricsSettingsRomanize,
      parentPath: SettingsPaths.lyrics,
      buildAll: true,
      children: [
        SetupCard(
          children: [
            KSwitchRow(
              leading: const Icon(KIcons.languages),
              title: Text(l.lyricsReadingShow),
              subtitle: Text(l.lyricsSettingsRomanizeDesc),
              switchLabel: l.lyricsReadingShow,
              value: enabled,
              onChanged: (v) =>
                  ref.read(readingEnabledProvider.notifier).set(v),
            ),
          ],
        ),
        KDependentRows(visible: enabled, child: const _ReadingSections()),
      ],
    );
  }
}

class _ReadingSections extends ConsumerWidget {
  const _ReadingSections();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return Column(
      spacing: SettingsScaffold.blockGap,
      children: [
        SetupSection(
          title: Text(l.lyricsReadingLanguages),
          hint: l.lyricsReadingLanguagesHint,
          hintTitle: l.lyricsReadingLanguages,
          hintTooltip: l.settingsSectionHintTooltip(l.lyricsReadingLanguages),
          children: [
            LyricsChoiceRow<JaReadingStyle>(
              glyph: 'あ',
              title: l.lyricsLangJa,
              caption: l.lyricsReadingJapaneseHint,
              provider: readingJaStyleProvider,
              choices: [
                LyricsChoice(
                  JaReadingStyle.furiganaAndRomaji,
                  l.lyricsReadingBoth,
                  subtitle: l.lyricsSettingsDefault,
                ),
                LyricsChoice(
                  JaReadingStyle.furiganaOnly,
                  l.lyricsReadingFurigana,
                ),
                LyricsChoice(JaReadingStyle.romajiOnly, l.lyricsReadingRomaji),
                LyricsChoice(JaReadingStyle.off, l.lyricsReadingNone),
              ],
            ),
            LyricsChoiceRow<ZhReadingStyle>(
              glyph: '汉',
              title: l.lyricsReadingChinese,
              provider: readingZhStyleProvider,
              choices: [
                LyricsChoice(
                  ZhReadingStyle.pinyinUnder,
                  l.lyricsReadingPinyinUnder,
                  subtitle: l.lyricsSettingsDefault,
                ),
                LyricsChoice(
                  ZhReadingStyle.pinyinAbove,
                  l.lyricsReadingPinyinAbove,
                ),
                LyricsChoice(
                  ZhReadingStyle.pinyinBoth,
                  l.lyricsReadingPinyinBoth,
                ),
                LyricsChoice(ZhReadingStyle.off, l.lyricsReadingNone),
              ],
            ),
            LyricsChoiceRow<KoReadingStyle>(
              glyph: '한',
              title: l.lyricsLangKo,
              provider: readingKoStyleProvider,
              choices: [
                LyricsChoice(
                  KoReadingStyle.romaja,
                  l.lyricsReadingRomaja,
                  subtitle: l.lyricsSettingsDefault,
                ),
                LyricsChoice(KoReadingStyle.off, l.lyricsReadingNone),
              ],
            ),
          ],
        ),
        SetupSection(
          title: Text(l.settingsAppearanceDisplayTitle),
          children: [
            LyricsChoiceRow<ReadingSize>(
              icon: KIcons.textSize,
              title: l.lyricsReadingSize,
              caption: l.lyricsReadingSizeHint,
              provider: readingSizeProvider,
              choices: [
                LyricsChoice(ReadingSize.small, l.lyricsSettingsSizeSmall),
                LyricsChoice(
                  ReadingSize.medium,
                  l.lyricsSettingsSizeMedium,
                  subtitle: l.lyricsSettingsDefault,
                ),
                LyricsChoice(ReadingSize.large, l.lyricsSettingsSizeLarge),
              ],
            ),
          ],
        ),
        SetupSection(
          title: Text(l.lyricsReadingSourceSection),
          children: [
            LyricsChoiceRow<ReadingSourceMode>(
              icon: KIcons.extension,
              title: l.lyricsReadingSource,
              caption: l.lyricsReadingSourceHint,
              provider: readingSourceProvider,
              choices: [
                for (final mode in ReadingSourceMode.values)
                  LyricsChoice(
                    mode,
                    readingSourceName(l, mode),
                    enabled: mode != ReadingSourceMode.aiPlugin,
                    subtitle: switch (mode) {
                      ReadingSourceMode.auto => l.lyricsReadingAutoDesc,
                      ReadingSourceMode.onDeviceOnly =>
                        l.lyricsReadingLocalDesc,
                      ReadingSourceMode.aiPlugin => l.appComingSoon,
                    },
                  ),
              ],
            ),
          ],
        ),
        const ReadingDictionarySection(),
        SetupSection(
          title: Text(l.settingsDataTitle),
          children: [
            StoredDataRow(
              data: ref.watch(readingCacheProvider),
              title: l.lyricsReadingClear,
              description: l.lyricsReadingClearDesc,
              confirmTitle: l.lyricsReadingClearTitle,
              confirmMessage: l.lyricsReadingClearMessage,
            ),
          ],
        ),
      ],
    );
  }
}
