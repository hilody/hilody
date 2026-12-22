import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/reading/reading_prefs.dart';
import '../../../../lyrics/state/reading/lyrics_reading_provider.dart';
import '../../../../lyrics/state/reading/reading_settings.dart';
import '../../../../lyrics/ui/reading/reading_names.dart';
import '../../../../text/domain/romanizer.dart';
import '../../settings_routes.dart';
import '../data/stored_data_row.dart';
import '../settings_scaffold.dart';
import 'lyrics_choice_row.dart';
import 'reading_dictionary_section.dart';
import 'reading_plugin_row.dart';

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
              title: readingLangName(l, ReadingLang.ja),
              caption: l.lyricsReadingJapaneseHint,
              provider: readingJaStyleProvider,
              choices: _styles(
                l,
                JaReadingStyle.values,
                ReadingPrefs.defaults.jaStyle,
              ),
            ),
            LyricsChoiceRow<ZhReadingStyle>(
              glyph: '汉',
              title: readingLangName(l, ReadingLang.zh),
              provider: readingZhStyleProvider,
              choices: _styles(
                l,
                ZhReadingStyle.values,
                ReadingPrefs.defaults.zhStyle,
              ),
            ),
            LyricsChoiceRow<KoReadingStyle>(
              glyph: '한',
              title: readingLangName(l, ReadingLang.ko),
              provider: readingKoStyleProvider,
              choices: _styles(
                l,
                KoReadingStyle.values,
                ReadingPrefs.defaults.koStyle,
              ),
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
                    subtitle: readingSourceDescription(l, mode),
                  ),
              ],
            ),
            KDependentRows(
              visible:
                  ref.watch(readingSourceProvider) ==
                  ReadingSourceMode.aiPlugin,
              child: const ReadingPluginRow(),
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

  static List<LyricsChoice<T>> _styles<T extends Enum>(
    AppLocalizations l,
    List<T> values,
    T fallback,
  ) => [
    for (final style in values)
      LyricsChoice(
        style,
        readingStyleName(l, style),
        subtitle: style == fallback ? l.lyricsSettingsDefault : null,
      ),
  ];
}
