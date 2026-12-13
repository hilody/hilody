import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/plugin_seek_style.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_draw.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/domain/seek_style_tuning.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../plugins/plugin_paths.dart';
import 'seek_bar_all_plugins_sheet.dart';
import 'seek_bar_draw_views.dart';
import 'seek_bar_preview_clock.dart';

/// Opens the sheet of a plugin. [listSheet] is the context of the "all
/// plugins" sheet it was opened from, which closes with it when the plugin is
/// removed, so the question and the toast come up on the page.
typedef SeekTuneCallback = void Function(
  InstalledSeekStyle plugin, {
  BuildContext? listSheet,
});

/// Most plugin cards the page shows; the rest are behind "Tất cả kiểu từ
/// plugin".
const int seekPluginCardCap = 6;

/// The plugins shown as cards: at most [seekPluginCardCap], the one in use
/// (even an unreadable one that is only waiting) always among them, first
/// when it would come after the cap. Order is the list's (name, then id).
List<InstalledSeekStyle> seekPluginCardsOf(
  List<InstalledSeekStyle> all,
  SeekStyleChoice stored,
) {
  if (all.length <= seekPluginCardCap) return all;
  final cards = all.take(seekPluginCardCap).toList();
  if (stored is! PluginSeekStyle) return cards;
  final at = all.indexWhere((p) => p.installId == stored.installId);
  if (at < seekPluginCardCap) return cards;
  return [all[at], ...cards.take(seekPluginCardCap - 1)];
}

/// The card of [plugin] for a [KPreviewCardGroup] or the all-plugins sheet.
/// Selection and ★ come from what is **shown** (the resolver); an unreadable
/// plugin keeps a card whose tap opens its sheet and which never becomes the
/// choice by itself.
KPreviewOption<SeekStyleChoice?> seekPluginOption({
  required AppLocalizations l10n,
  required InstalledSeekStyle plugin,
  required ResolvedSeekStyles resolved,
  required SeekStyleTuning tuning,
  required bool playing,
  required void Function(InstalledSeekStyle plugin) onTune,
}) {
  final id = plugin.installId;
  final shown = resolved.shownMain;
  final selected = shown is DrawnPlugin && shown.plugin.installId == id;
  final star = resolved.shownFallback;
  final starred = star is DrawnPlugin && star.plugin.installId == id;
  final unreadable = !plugin.isReadable;
  final waiting = resolved.main == PluginSeekStyle(id);
  return KPreviewOption<SeekStyleChoice?>(
    value: PluginSeekStyle(id),
    preview: unreadable
        ? const SizedBox.shrink()
        : SeekDrawPreview(
            draw: seekStyleDrawOf(DrawnPlugin(plugin), tuning),
            playing: playing,
            animate: selected,
          ),
    title: plugin.name,
    caption: unreadable
        ? (waiting
              ? l10n.settingsSeekBarUnreadableWaiting
              : l10n.settingsSeekBarUnreadableCaption)
        : plugin.description,
    unreadable: unreadable,
    fallback: starred,
    fallbackLabel: l10n.settingsSeekBarFallbackMark,
    selectedHint: l10n.settingsSeekBarCardSelectedHint(plugin.name),
    onReselect: () => onTune(plugin),
    onLongPress: unreadable ? null : () => onTune(plugin),
  );
}

/// The "Từ plugin" group of the style page: up to six cards, a row to the
/// full list when there are more, or the empty state with a way to the store.
/// Nothing at all while the installed plugins are still loading.
class SeekBarPluginGroup extends ConsumerWidget {
  const SeekBarPluginGroup({
    super.key,
    required this.clock,
    required this.onTune,
  });

  final SeekPreviewClock clock;

  /// Opens the sheet of [plugin] (the style in use, or an unreadable one).
  final SeekTuneCallback onTune;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final installed = ref.watch(installedSeekStylesProvider);
    // Loading, or the list could not be read: nothing, never "no plugins".
    if (installed.hasError || !installed.hasValue) {
      return const SizedBox.shrink();
    }
    final all = installed.requireValue.list;
    final resolved = ref.watch(resolvedSeekStyleProvider);
    final tuning = ref.watch(seekStyleTuningProvider);
    final shown = resolved.shownMain;
    final selected = shown is DrawnPlugin
        ? PluginSeekStyle(shown.plugin.installId)
        : null;
    final cards = seekPluginCardsOf(all, resolved.main);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const KGap(KSpace.x4),
        Text(
          l10n.settingsSeekBarGroupPlugin,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const KGap(KSpace.x2),
        if (all.isEmpty)
          _empty(context, l10n)
        else ...[
          ValueListenableBuilder<bool>(
            valueListenable: clock.playingListenable,
            builder: (context, playing, _) =>
                KPreviewCardGroup<SeekStyleChoice?>(
                  selected: selected,
                  onChanged: (v) {
                    if (v != null) {
                      ref.read(seekStyleChoiceProvider.notifier).set(v);
                    }
                  },
                  options: [
                    for (final p in cards)
                      seekPluginOption(
                        l10n: l10n,
                        plugin: p,
                        resolved: resolved,
                        tuning: tuning,
                        playing: playing,
                        onTune: onTune,
                      ),
                  ],
                ),
          ),
          if (all.length > seekPluginCardCap) ...[
            const KGap(KSpace.x3),
            SetupCard(
              children: [
                SetupValueRow(
                  title: Text(l10n.settingsSeekBarAllPlugins(all.length)),
                  value: const SizedBox.shrink(),
                  onTap: () => showSeekBarAllPluginsSheet(
                    context,
                    clock: clock,
                    onTune: onTune,
                    returnFocus: FocusManager.instance.primaryFocus,
                  ),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _empty(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.settingsSeekBarPluginEmpty,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const KGap(KSpace.x3),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: KModalButton(
                label: l10n.settingsSeekBarOpenStore,
                emphasis: KModalEmphasis.tonal,
                onPressed: () =>
                    context.push(PluginPaths.storeForKind('seekbar')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
