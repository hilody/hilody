import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/plugin_seek_style.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/domain/seek_style_tuning.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import 'seek_bar_plugin_group.dart';
import 'seek_bar_preview_clock.dart';

/// Opens "Kiểu từ plugin (N)": every seek bar plugin as a card. A tap uses the
/// style at once and the sheet stays open; a tap on the style in use (or on an
/// unreadable one) opens its own sheet through [onTune].
Future<void> showSeekBarAllPluginsSheet(
  BuildContext context, {
  required SeekPreviewClock clock,
  required void Function(InstalledSeekStyle plugin) onTune,
  FocusNode? returnFocus,
}) => showKAdaptiveSheet<void>(
  context,
  returnFocus: returnFocus,
  builder: (_) => SeekBarAllPluginsSheet(clock: clock, onTune: onTune),
);

/// Rows of two cards in a lazy list, so only the rows on screen build their
/// pictures (and decode their skins).
class SeekBarAllPluginsSheet extends ConsumerWidget {
  const SeekBarAllPluginsSheet({
    super.key,
    required this.clock,
    required this.onTune,
  });

  final SeekPreviewClock clock;
  final void Function(InstalledSeekStyle plugin) onTune;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final all = ref.watch(
      installedSeekStylesProvider.select((a) => a.value?.list),
    );
    final list = all ?? const <InstalledSeekStyle>[];
    final resolved = ref.watch(resolvedSeekStyleProvider);
    final tuning = ref.watch(seekStyleTuningProvider);
    final columns = KPreviewCardGroup.columnsFor(
      FormFactor.of(context),
      MediaQuery.textScalerOf(context).scale(1),
    ).clamp(1, 2);
    final rows = (list.length / columns).ceil();
    final height = MediaQuery.sizeOf(context).height * 0.6;
    return KCustomiseSheetFrame(
      title: l10n.settingsSeekBarAllPluginsTitle(list.length),
      closeTooltip: l10n.settingsSeekBarCustomiseClose,
      onClose: () => Navigator.of(context).maybePop(),
      caption: l10n.settingsSeekBarAllPluginsCaption,
      children: [
        const KGap(KSpace.x3),
        SizedBox(
          height: height,
          child: ValueListenableBuilder<bool>(
            valueListenable: clock.playingListenable,
            builder: (context, playing, _) => ListView.builder(
              itemCount: rows,
              itemBuilder: (context, row) => Padding(
                padding: const EdgeInsets.only(bottom: KSpace.x3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var c = 0; c < columns; c++) ...[
                      if (c > 0) const KGap(KSpace.x3),
                      Expanded(
                        child: row * columns + c < list.length
                            ? _card(
                                ref,
                                l10n,
                                list[row * columns + c],
                                resolved,
                                tuning,
                                playing,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _card(
    WidgetRef ref,
    AppLocalizations l10n,
    InstalledSeekStyle plugin,
    ResolvedSeekStyles resolved,
    SeekStyleTuning tuning,
    bool playing,
  ) {
    final option = seekPluginOption(
      l10n: l10n,
      plugin: plugin,
      resolved: resolved,
      tuning: tuning,
      playing: playing,
      onTune: onTune,
    );
    final id = plugin.installId;
    final shown = resolved.shownMain;
    final selected = shown is DrawnPlugin && shown.plugin.installId == id;
    return KSeekStyleCard(
      preview: option.preview,
      title: option.title,
      caption: option.caption,
      selected: selected,
      unreadable: option.unreadable,
      fallback: option.fallback,
      fallbackLabel: option.fallbackLabel,
      selectedHint: option.selectedHint,
      // The sheet stays open: a tap uses the style, a second tap tunes it.
      onTap: () {
        if (option.unreadable || selected) {
          onTune(plugin);
        } else {
          ref.read(seekStyleChoiceProvider.notifier).set(PluginSeekStyle(id));
        }
      },
    );
  }
}
