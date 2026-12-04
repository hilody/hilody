import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/ui/seek_bar_look.dart' show seekColoursOf;
import '../../../plugins/plugin_paths.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'seek_bar_colour_section.dart';
import 'seek_bar_fallback_picker.dart';
import 'seek_bar_preview_card.dart';
import 'seek_bar_preview_clock.dart';
import 'seek_bar_previews.dart';
import 'seek_bar_style_labels.dart';
import 'seek_bar_style_sheet.dart';

export 'seek_bar_style_labels.dart' show seekBarStyleTitle;

/// Seek bar sub-page of Appearance: a live preview on a pretend clock, then
/// one card per style. A tap on a card applies the style, a second tap on the
/// chosen card opens its options. The ★ on a card only marks the style shown
/// while a track has no waveform; the row under the cards changes it.
class SeekBarStylePage extends ConsumerStatefulWidget {
  const SeekBarStylePage({super.key});

  @override
  ConsumerState<SeekBarStylePage> createState() => _SeekBarStylePageState();
}

class _SeekBarStylePageState extends ConsumerState<SeekBarStylePage>
    with TickerProviderStateMixin {
  late final SeekPreviewClock _clock = SeekPreviewClock(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock.motionAllowed = !MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  // Focus goes back to whatever opened the sheet (the card).
  void _customise(SeekBarStyle style) => showSeekBarStyleSheet(
    context,
    style: style,
    clock: _clock,
    returnFocus: FocusManager.instance.primaryFocus,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title = l10n.settingsSeekBarStylesTitle;
    return SettingsScaffold(
      title: l10n.settingsAppearanceSeekBar,
      parentPath: SettingsPaths.appearance,
      maxWidth: KLayout.settingsWide,
      actions: [
        KIconButton(
          icon: KIcons.pluginStore,
          tooltip: l10n.settingsSeekBarStoreTooltip,
          onPressed: () => context.push(PluginPaths.storeForKind('seekbar')),
        ),
      ],
      children: [
        SeekPreviewCard(
          clock: _clock,
          onCustomise: () => _customise(ref.read(seekBarStyleProvider)),
        ),
        SetupSection(
          card: false,
          title: Text(title),
          hint: l10n.settingsSeekBarStylesHint,
          hintTooltip: l10n.settingsSectionHintTooltip(title),
          hintTitle: title,
          children: [
            _cards(l10n),
            const KGap(KSpace.x3),
            SetupCard(children: [_fallbackRow(l10n)]),
          ],
        ),
        const SeekBarColourSection(),
      ],
    );
  }

  Widget _cards(AppLocalizations l10n) {
    final style = ref.watch(seekBarStyleProvider);
    final fallback = ref.watch(seekBarFallbackShownProvider);
    final tuning = ref.watch(seekStyleTuningProvider);
    final paint = ref.watch(seekPaintProvider);
    final colors = seekColoursOf(paint, Theme.of(context).colorScheme);
    return ValueListenableBuilder<bool>(
      valueListenable: _clock.playingListenable,
      builder: (context, playing, _) => KPreviewCardGroup<SeekBarStyle>(
        selected: style,
        onChanged: (value) =>
            ref.read(seekBarStyleProvider.notifier).set(value),
        options: [
          for (final kind in SeekBarStyle.values)
            KPreviewOption(
              value: kind,
              preview: SeekStylePreview(
                style: kind,
                wave: waveOptionsOf(tuning, kind),
                squiggle: squiggleOptionsOf(tuning, kind),
                flat: flatOptionsOf(tuning, kind),
                paint: paint,
                colors: colors,
                playing: playing,
                animate: kind == style,
              ),
              title: seekBarStyleTitle(l10n, kind),
              caption: seekBarStyleCaption(l10n, kind),
              fallback: seekFallbackOf(kind) == fallback,
              fallbackLabel: l10n.settingsSeekBarFallbackMark,
              selectedHint: l10n.settingsSeekBarCardSelectedHint(
                seekBarStyleTitle(l10n, kind),
              ),
              onReselect: () => _customise(kind),
            ),
        ],
      ),
    );
  }

  /// Last row of the section: the style shown while a track has no waveform.
  Widget _fallbackRow(AppLocalizations l10n) {
    final shown = ref.watch(seekBarFallbackShownProvider);
    return SetupValueRow(
      title: Text(l10n.settingsSeekBarFallbackRowTitle),
      value: Text(
        l10n.settingsSeekBarFallbackRowValue(
          seekBarStyleTitle(l10n, seekFallbackStyle(shown)),
        ),
      ),
      onTap: () => showSeekBarFallbackPicker(
        context,
        ref,
        returnFocus: FocusManager.instance.primaryFocus,
      ),
    );
  }
}
