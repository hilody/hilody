import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/lyrics_settings.dart';
import '../../../../lyrics/ui/lyrics_place_names.dart';
import '../../../../fonts/state/font_selector.dart';
import '../../../../playback/state/seek_skin_random_provider.dart';
import '../../../../playback/state/small_player_providers.dart';
import '../../../first_run/ui/library_tabs_section.dart';
import '../../../first_run/ui/setup_mode.dart';
import '../../settings_routes.dart';
import '../../state/appearance_settings.dart';
import '../../state/display_settings.dart';
import '../settings_scaffold.dart';
import '../soon_row.dart';
import 'app_color_row.dart';
import 'fonts/font_labels.dart';
import '../lyrics/lyrics_style_page.dart' show lyricsStyleInUseName;
import 'now_playing_cover_labels.dart';
import 'seek_bar_style_labels.dart' show seekBarDrawnTitle;
import 'small_player_page.dart' show smallPlayerName;
import 'theme_language_rows.dart';

/// Text size step shown as "Default".
const int _defaultTextScale = 100;

/// Appearance: theme and language (the first-run rows), colour and motion,
/// text, display, and the library tabs.
class AppearanceSettingsPage extends ConsumerStatefulWidget {
  const AppearanceSettingsPage({super.key});

  @override
  ConsumerState<AppearanceSettingsPage> createState() =>
      _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState
    extends ConsumerState<AppearanceSettingsPage> {
  final _textSizeKey = GlobalKey();

  Future<void> _pickTextSize(AppLocalizations l10n, int current) async {
    final notifier = ref.read(appTextScaleProvider.notifier);
    final chosen = await showSelectionPicker<int>(
      context,
      anchor: _textSizeKey,
      anchorAlign: KAnchorAlign.end,
      title: Text(l10n.settingsAppearanceTextSize),
      selected: current,
      options: [
        for (final step in textScaleSteps)
          SelectionOption(
            value: step,
            title: Text(l10n.settingsPercent(step)),
            subtitle: step == _defaultTextScale
                ? Text(l10n.settingsAppearanceTextSizeDefault)
                : null,
          ),
      ],
    );
    if (chosen != null) await notifier.set(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = ref.watch(themeChoiceProvider);
    final pureBlack = ref.watch(pureBlackProvider);
    final motion = ref.watch(appMotionProvider);
    final textScale = ref.watch(appTextScaleProvider);
    final seekStyle = ref.watch(
      seekRandomResolvedStyleProvider.select((r) => r.shownMain),
    );
    final font = ref.watch(activeFontProvider);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    // Pure black only changes the dark theme: hidden with the Light theme.
    final pureBlackHidden = theme == ThemeChoice.light;
    return SettingsScaffold(
      title: l10n.settingsRootAppearance,
      parentPath: SettingsPaths.root,
      children: [
        SetupSection(
          title: Text(l10n.scanSetupAppearanceTitle),
          children: const [ThemeLanguageRows()],
        ),
        SetupSection(
          title: Text(l10n.settingsAppearanceColorMotionTitle),
          children: [
            const AppColorRow(),
            KDependentRows(
              visible: !pureBlackHidden,
              child: KSwitchRow(
                leading: const Icon(KIcons.pureBlack),
                title: Text(l10n.settingsAppearancePureBlack),
                subtitle: Text(l10n.settingsAppearancePureBlackDesc),
                switchLabel: l10n.settingsAppearancePureBlack,
                value: pureBlack,
                onChanged: (v) => ref.read(pureBlackProvider.notifier).set(v),
              ),
            ),
            KSwitchRow(
              leading: const Icon(KIcons.motion),
              title: Text(l10n.settingsAppearanceMotion),
              subtitle: Text(l10n.settingsAppearanceMotionDesc),
              switchLabel: l10n.settingsAppearanceMotion,
              value: motion,
              onChanged: (v) => ref.read(appMotionProvider.notifier).set(v),
            ),
          ],
        ),
        SetupSection(
          title: Text(l10n.settingsAppearanceTextTitle),
          children: [
            SetupValueRow(
              icon: KIcons.font,
              title: Text(l10n.settingsAppearanceFont),
              value: Text(fontLabel(l10n, font)),
              onTap: () => context.push(SettingsPaths.fonts),
            ),
            SetupValueRow(
              anchorKey: _textSizeKey,
              icon: KIcons.textSize,
              title: Text(l10n.settingsAppearanceTextSize),
              value: Text(l10n.settingsPercent(textScale)),
              onTap: () => _pickTextSize(l10n, textScale),
            ),
          ],
        ),
        SetupSection(
          title: Text(l10n.settingsAppearanceDisplayTitle),
          children: [
            SetupValueRow(
              icon: KIcons.seekBar,
              title: Text(l10n.settingsAppearanceSeekBar),
              value: Text(seekBarDrawnTitle(l10n, seekStyle)),
              onTap: () => context.push(SettingsPaths.seekBar),
            ),
            // The desktop has its player bar.
            if (!desktop)
              SetupValueRow(
                icon: KIcons.smallPlayer,
                title: Text(l10n.settingsSmallPlayer),
                value: Text(
                  smallPlayerName(l10n, ref.watch(smallPlayerProvider)),
                ),
                onTap: () => context.push(SettingsPaths.smallPlayer),
              ),
            SetupValueRow(
              icon: KIcons.lyricsStyle,
              title: Text(l10n.lyricsStyleSetting),
              value: Text(lyricsStyleInUseName(ref, l10n)),
              onTap: () => context.push(SettingsPaths.lyricsStyle),
            ),
            // The phone page only: the desktop one has its own cover.
            if (!desktop)
              SetupValueRow(
                icon: KIcons.image,
                title: Text(l10n.settingsNowPlaying),
                value: Text(
                  l10n.settingsNowPlayingValue(
                    nowPlayingCoverName(
                      l10n,
                      ref.watch(nowPlayingCoverProvider),
                    ),
                    lyricsPlaceName(
                      l10n,
                      ref.watch(lyricsNowPlayingPlaceProvider),
                    ),
                  ),
                ),
                onTap: () => context.push(SettingsPaths.nowPlaying),
              ),
            if (desktop)
              SoonRow(
                icon: KIcons.windowFrame,
                title: Text(l10n.settingsAppearanceWindowFrame),
                desc:
                    '${l10n.settingsAppearanceWindowFrameDesc}\n'
                    '${l10n.settingsAppearanceWindowFrameApply}',
              ),
          ],
        ),
        const LibraryTabsSection(mode: SetupMode.settings),
      ],
    );
  }
}
