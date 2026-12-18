import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/plugin_seek_style.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/ui/seek_bar_look.dart' show seekColoursOf;
import '../../../plugins/plugin_paths.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'seek_bar_colour_section.dart';
import 'seek_bar_fallback_picker.dart';
import 'seek_bar_plugin_group.dart';
import 'seek_bar_plugin_sheet.dart';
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

  void _customisePlugin(InstalledSeekStyle plugin, {BuildContext? listSheet}) =>
      showSeekBarPluginSheet(
        context,
        installId: plugin.installId,
        listSheet: listSheet,
        clock: _clock,
        returnFocus: FocusManager.instance.primaryFocus,
      );

  /// The sheet of the style in use (the plugin's, or the built-in one that is
  /// drawn: Vạch while a plugin cannot be read).
  void _customiseShown() {
    final shown = ref.read(resolvedSeekStyleProvider).shownMain;
    switch (shown) {
      case DrawnBuiltin(:final style):
        _customise(style);
      case DrawnPlugin(:final plugin):
        _customisePlugin(plugin);
      case DrawnSkin():
      case null:
        break;
    }
  }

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
        SeekPreviewCard(clock: _clock, onCustomise: _customiseShown),
        SetupSection(
          card: false,
          title: Text(title),
          hint: l10n.settingsSeekBarStylesHint,
          hintTooltip: l10n.settingsSectionHintTooltip(title),
          hintTitle: title,
          children: [
            _groupLabel(context, l10n.settingsSeekBarGroupBuiltin),
            const KGap(KSpace.x2),
            _cards(l10n),
            SeekBarPluginGroup(clock: _clock, onTune: _customisePlugin),
            const KGap(KSpace.x3),
            SetupCard(children: [_fallbackRow(l10n)]),
          ],
        ),
        const SeekBarColourSection(),
      ],
    );
  }

  Widget _groupLabel(BuildContext context, String text) => Text(
    text,
    style: Theme.of(context).textTheme.titleSmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );

  Widget _cards(AppLocalizations l10n) {
    final resolved = ref.watch(resolvedSeekStyleProvider);
    final tuning = ref.watch(seekStyleTuningProvider);
    final paint = ref.watch(seekPaintProvider);
    final colors = seekColoursOf(paint, Theme.of(context).colorScheme);
    final shown = resolved.shownMain;
    final shownStyle = shown is DrawnBuiltin ? shown.style : null;
    final star = resolved.shownFallback;
    return ValueListenableBuilder<bool>(
      valueListenable: _clock.playingListenable,
      builder: (context, playing, _) => KPreviewCardGroup<SeekStyleChoice?>(
        selected: shownStyle == null ? null : BuiltinSeekStyle(shownStyle),
        onChanged: (value) {
          if (value != null) {
            ref.read(seekStyleChoiceProvider.notifier).set(value);
          }
        },
        options: [
          for (final kind in SeekBarStyle.values)
            KPreviewOption<SeekStyleChoice?>(
              value: BuiltinSeekStyle(kind),
              preview: SeekStylePreview(
                style: kind,
                wave: waveOptionsOf(tuning, kind),
                squiggle: squiggleOptionsOf(tuning, kind),
                strands: strandsOptionsOf(tuning, kind),
                flat: flatOptionsOf(tuning, kind),
                paint: paint,
                colors: colors,
                playing: playing,
                animate: kind == shownStyle,
              ),
              title: seekBarStyleTitle(l10n, kind),
              caption: seekBarStyleCaption(l10n, kind),
              fallback: star == DrawnBuiltin(kind),
              fallbackLabel: l10n.settingsSeekBarFallbackMark,
              selectedHint: l10n.settingsSeekBarCardSelectedHint(
                seekBarStyleTitle(l10n, kind),
              ),
              // A tap on the shown card opens its sheet only when it is also
              // the stored choice; Vạch standing in for an unreadable plugin
              // is chosen (written) instead, so the stored plugin gives way.
              onReselect: resolved.main == BuiltinSeekStyle(kind)
                  ? () => _customise(kind)
                  : null,
              onLongPress: () => _customise(kind),
            ),
        ],
      ),
    );
  }

  /// Last row of the section: the style shown while a track has no waveform.
  Widget _fallbackRow(AppLocalizations l10n) {
    final resolved = ref.watch(resolvedSeekStyleProvider);
    final shown = resolved.shownFallback;
    final name = seekBarDrawnTitle(l10n, shown);
    final broken = resolved.unreadableFallback;
    return SetupValueRow(
      title: Text(l10n.settingsSeekBarFallbackRowTitle),
      value: Text(
        broken == null
            ? l10n.settingsSeekBarFallbackRowValue(name)
            : l10n.settingsSeekBarFallbackRowValueBroken(name, broken.name),
      ),
      onTap: () => showSeekBarFallbackPicker(
        context,
        ref,
        returnFocus: FocusManager.instance.primaryFocus,
      ),
    );
  }
}
