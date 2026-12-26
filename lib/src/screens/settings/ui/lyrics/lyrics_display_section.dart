import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../../lyrics/domain/lyrics_style_choice.dart';
import '../../../../lyrics/state/lyrics_settings.dart';
import '../../../../lyrics/state/reading/reading_settings.dart';
import '../../../../lyrics/state/resolved_lyrics_style_provider.dart';
import '../../../../lyrics/ui/lyrics_place_names.dart';
import '../../../../lyrics/ui/reading/reading_names.dart';
import '../../../../lyrics/ui/style/lyrics_style_look.dart';
import '../../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import '../../settings_routes.dart';
import '../soon_row.dart';
import 'lyrics_choice_row.dart';
import 'lyrics_style_page.dart';

/// "Hiển thị lời": four pickers, the transliteration page, where the phone's
/// Now Playing puts the lyrics and the mobile keep-awake placeholder.
class LyricsDisplaySection extends ConsumerWidget {
  const LyricsDisplaySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final form = FormFactor.of(context);
    final mobile = form != FormFactor.desktop;
    final dflt = l10n.lyricsSettingsDefault;
    final resolved = ref.watch(resolvedLyricsStyleProvider);
    // A drawn skin is named, not the built-in style it draws over.
    final choice = ref.watch(lyricsStyleChoiceProvider);
    final skinName = resolved.skin == null || choice is! SkinLyricsStyle
        ? null
        : ref
              .watch(installedLyricsSkinsSourceProvider)
              .value
              ?.where((s) => s.installId == choice.installId)
              .firstOrNull
              ?.name;
    return SetupSection(
      title: Text(l10n.lyricsSettingsDisplay),
      children: [
        LyricsChoiceRow<LyricsFontScale>(
          icon: KIcons.textSize,
          title: l10n.lyricsSettingsFontSize,
          caption: l10n.lyricsSettingsFontSizeCaption,
          provider: lyricsFontScaleProvider,
          choices: [
            LyricsChoice(LyricsFontScale.small, l10n.lyricsSettingsSizeSmall),
            LyricsChoice(
              LyricsFontScale.medium,
              l10n.lyricsSettingsSizeMedium,
              subtitle: dflt,
            ),
            LyricsChoice(LyricsFontScale.large, l10n.lyricsSettingsSizeLarge),
          ],
        ),
        SetupValueRow(
          icon: KIcons.lyricsStyle,
          title: Text(l10n.lyricsStyleSetting),
          value: Text(skinName ?? lyricsStyleName(l10n, resolved.style)),
          onTap: () => context.push(SettingsPaths.lyricsStyle),
        ),
        LyricsChoiceRow<LyricsAlign>(
          icon: KIcons.flatList,
          title: l10n.lyricsSettingsAlign,
          caption: l10n.lyricsSettingsAlignCaption,
          provider: lyricsAlignProvider,
          disabledReason: lyricsStyleLook(resolved.style, const []).alignsLeft
              ? l10n.lyricsSettingsAlignLeftStyle
              : null,
          choices: [
            LyricsChoice(
              LyricsAlign.style,
              l10n.lyricsSettingsAlignStyle,
              subtitle: dflt,
            ),
            LyricsChoice(LyricsAlign.start, l10n.lyricsSettingsAlignStart),
            LyricsChoice(LyricsAlign.center, l10n.lyricsSettingsAlignCenter),
          ],
        ),
        LyricsChoiceRow<LyricsAutoReturn>(
          icon: KIcons.rescan,
          title: l10n.lyricsSettingsAutoReturn,
          caption: l10n.lyricsSettingsAutoReturnCaption,
          provider: lyricsAutoReturnProvider,
          choices: [
            LyricsChoice(
              LyricsAutoReturn.off,
              l10n.lyricsSettingsAutoReturnOff,
              subtitle: dflt,
            ),
            LyricsChoice(LyricsAutoReturn.s3, l10n.lyricsSettingsAutoReturn3),
            LyricsChoice(LyricsAutoReturn.s5, l10n.lyricsSettingsAutoReturn5),
            LyricsChoice(LyricsAutoReturn.s10, l10n.lyricsSettingsAutoReturn10),
          ],
        ),
        LyricsChoiceRow<LyricsDim>(
          icon: KIcons.hideFromLibrary,
          title: l10n.lyricsSettingsDim,
          provider: lyricsDimProvider,
          choices: [
            LyricsChoice(
              LyricsDim.light,
              l10n.lyricsSettingsDimLight,
              subtitle: dflt,
            ),
            LyricsChoice(LyricsDim.strong, l10n.lyricsSettingsDimStrong),
            LyricsChoice(LyricsDim.off, l10n.lyricsSettingsDimOff),
          ],
        ),
        SetupValueRow(
          icon: KIcons.languages,
          title: Text(l10n.lyricsSettingsRomanize),
          value: Text(
            ref.watch(readingEnabledProvider)
                ? l10n.lyricsReadingEnabled(
                    readingSourceName(l10n, ref.watch(readingSourceProvider)),
                  )
                : l10n.lyricsReadingOff,
          ),
          onTap: () => context.push(SettingsPaths.reading),
        ),
        if (form == FormFactor.mobile)
          SetupValueRow(
            icon: KIcons.lyrics,
            title: Text(l10n.lyricsPlaceSetting),
            value: Text(
              lyricsPlaceName(l10n, ref.watch(lyricsNowPlayingPlaceProvider)),
            ),
            onTap: () => context.push(SettingsPaths.lyricsNowPlaying),
          ),
        if (mobile)
          SoonRow(
            icon: KIcons.themeLight,
            title: Text(l10n.lyricsSettingsKeepAwake),
            desc: l10n.lyricsSettingsKeepAwakeDesc,
          ),
      ],
    );
  }
}
