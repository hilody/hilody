import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/plugin_seek_style.dart';
import '../../../../playback/domain/plugin_style_origin.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_draw.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/domain/seek_style_tuning.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../plugins/domain/package/seekbar_spec.dart' as spec;
import '../../../../plugins/state/install_ops.dart';
import '../../../plugins/remove/remove_flow.dart';
import 'seek_bar_preview_card.dart';
import 'seek_bar_preview_clock.dart';
import 'seek_bar_style_labels.dart';
import 'seek_bar_style_rows.dart';

/// Opens the sheet of the installed plugin [installId] (bottom sheet on the
/// mobile shell, side sheet on desktop). [pageContext] is the page's own
/// context: the 🗑 closes the sheet, then asks on that page and says how it
/// went there.
Future<void> showSeekBarPluginSheet(
  BuildContext pageContext, {
  required String installId,
  required SeekPreviewClock clock,
  BuildContext? listSheet,
  FocusNode? returnFocus,
}) => showKAdaptiveSheet<void>(
  pageContext,
  returnFocus: returnFocus,
  builder: (_) => SeekBarPluginSheet(
    installId: installId,
    clock: clock,
    pageContext: pageContext,
    listSheet: listSheet,
  ),
);

/// "Tuỳ chỉnh · {plugin}": the plugin variant of the style sheet. Màu (own
/// colours or the page's), the rows of its base with the plugin's own values
/// as the origin, rows the plugin fixes locked with their reason, the ★
/// switch for a flat or squiggle base, "reset all to the plugin" and 🗑.
/// A plugin that cannot be read gets the reason and the 🗑 only.
class SeekBarPluginSheet extends ConsumerWidget {
  const SeekBarPluginSheet({
    super.key,
    required this.installId,
    required this.clock,
    required this.pageContext,
    this.listSheet,
  });

  final String installId;
  final SeekPreviewClock clock;
  final BuildContext pageContext;

  /// The "all plugins" sheet this one was opened over, closed with it on
  /// remove so the dialog and the toast are on the page.
  final BuildContext? listSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final plugin = ref.watch(
      installedSeekStylesProvider.select((a) => a.value?.byId[installId]),
    );
    // The plugin left while its sheet was open (removed elsewhere): close.
    ref.listen(
      installedSeekStylesProvider.select((a) => a.value?.byId[installId]),
      (previous, next) {
        if (previous != null && next == null && context.mounted) {
          // Only this sheet's own route: a dialog above it stays.
          final route = ModalRoute.of(context);
          if (route != null && route.isActive) {
            Navigator.of(context).removeRoute(route);
          }
        }
      },
    );
    if (plugin == null) return const SizedBox.shrink();
    final frame = Builder(
      builder: (context) => plugin.isReadable
          ? _readable(context, ref, l10n, plugin)
          : _unreadable(context, ref, l10n, plugin),
    );
    // The side sheet is a route above the root scaffold: it gets a messenger
    // of its own (see the built-in sheet).
    if (FormFactor.of(context) != FormFactor.desktop) return frame;
    return ScaffoldMessenger(
      child: Scaffold(backgroundColor: Colors.transparent, body: frame),
    );
  }

  void _remove(BuildContext context, WidgetRef ref) {
    final ops = ref.read(installOpsProvider);
    Navigator.of(context).pop();
    final list = listSheet;
    if (list != null && list.mounted) Navigator.of(list).pop();
    if (pageContext.mounted) removePluginFlow(pageContext, ops, installId);
  }

  Widget _unreadable(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    InstalledSeekStyle plugin,
  ) {
    final held =
        ref.watch(seekStyleChoiceProvider) == PluginSeekStyle(installId);
    return KCustomiseSheetFrame(
      title: l10n.settingsSeekBarCustomiseTitle(plugin.name),
      closeTooltip: l10n.settingsSeekBarCustomiseClose,
      onClose: () => Navigator.of(context).maybePop(),
      removeTooltip: l10n.settingsSeekBarRemovePlugin,
      onRemove: () => _remove(context, ref),
      children: [
        const KGap(KSpace.x2),
        KInlineNotice(
          icon: KIcons.errorCircle,
          tone: KInlineNoticeTone.error,
          title: l10n.settingsSeekBarUnreadableTitle,
          message: switch (plugin.unreadable) {
            UnreadableReason.packageMissing =>
              l10n.settingsSeekBarUnreadablePackageMissing,
            UnreadableReason.reinstallFromFile =>
              l10n.settingsSeekBarUnreadableReinstall,
            _ => l10n.settingsSeekBarUnreadableBroken,
          },
        ),
        const KGap(KSpace.x3),
        Text(
          held
              ? l10n.settingsSeekBarUnreadableHeld(plugin.name)
              : l10n.settingsSeekBarUnreadableNotUsable,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _readable(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    InstalledSeekStyle plugin,
  ) {
    final seekbar = plugin.spec!;
    final origin = pluginOrigin(seekbar);
    final tuning = ref.watch(seekStyleTuningProvider);
    final notifier = ref.read(seekStyleTuningProvider.notifier);
    final draw = seekStyleDrawOf(DrawnPlugin(plugin), tuning);
    final rows = SeekStyleRows.plugin(
      l10n: l10n,
      plugin: origin,
      installId: installId,
      tuning: tuning,
      // `update` reads the state when the write happens, so two quick writes
      // both survive.
      write: (key, value) => notifier.update(
        (t) => origin.withValue(t, installId, key, value.name),
      ),
      reset: (key) =>
          notifier.update((t) => origin.withoutKey(t, installId, key)),
    );
    final changed = origin.changedKeys(tuning, installId).isNotEmpty;
    final author = plugin.author;
    final base = seekBarStyleTitle(l10n, origin.base);
    return KCustomiseSheetFrame(
      title: l10n.settingsSeekBarCustomiseTitle(plugin.name),
      closeTooltip: l10n.settingsSeekBarCustomiseClose,
      onClose: () => Navigator.of(context).maybePop(),
      preview: SeekDemoBar.draw(clock: clock, draw: draw),
      caption: plugin.description.isEmpty ? null : plugin.description,
      subline: author == null || author.isEmpty
          ? l10n.settingsSeekBarSublinePlugin(base)
          : l10n.settingsSeekBarSublinePluginBy(base, author),
      resetLabel: l10n.settingsSeekBarResetAllPlugin,
      resetEnabled: changed,
      onReset: () {
        notifier.update(
          (t) => t.withoutStyle(PluginStyleOrigin.tuningId(installId)),
        );
        showAppSnackBar(
          context,
          l10n.settingsSeekBarResetAllPluginDone(plugin.name),
        );
      },
      removeTooltip: l10n.settingsSeekBarRemovePlugin,
      onRemove: () => _remove(context, ref),
      children: [
        _colourRow(context, l10n, seekbar, origin, tuning, notifier),
        ...rows.build(),
        ?_starSwitch(context, ref, l10n, plugin),
      ],
    );
  }

  /// Màu: own colours or the page's. A plugin with theme roles only has no
  /// choice, so it says where its colour comes from.
  Widget _colourRow(
    BuildContext context,
    AppLocalizations l10n,
    spec.SeekbarSpec seekbar,
    PluginStyleOrigin origin,
    SeekStyleTuning tuning,
    SeekStyleTuningNotifier notifier,
  ) {
    if (!origin.ownColours) {
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.x2 + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.settingsSeekBarSheetColourRow,
              style: theme.textTheme.bodyLarge,
            ),
            const KGap(KSpace.x2),
            Text(
              l10n.settingsSeekBarColourRoleOnly,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    final mine = origin.usesMyColour(tuning, installId);
    return KSegmentedRow<bool>(
      title: l10n.settingsSeekBarSheetColourRow,
      value: mine,
      description: mine
          ? l10n.settingsSeekBarColourMineDesc
          : l10n.settingsSeekBarColourOwnDesc,
      onChanged: (v) => notifier.update(
        (t) => origin.withValue(t, installId, 'colour', v ? 'mine' : 'plugin'),
      ),
      resetLabel: mine ? l10n.settingsSeekBarColourBackToPlugin : null,
      onReset: mine
          ? () => notifier.update(
              (t) => origin.withoutKey(t, installId, 'colour'),
            )
          : null,
      segments: [
        KSegment<bool>(
          value: false,
          label: l10n.settingsSeekBarColourOwn,
          leading: _Dots(seekbar),
        ),
        KSegment<bool>(value: true, label: l10n.settingsSeekBarColourMine),
      ],
    );
  }

  /// The ★ switch of a plugin on a flat or squiggle base: on and locked for
  /// the plugin that holds ★; on another moves ★ here, never the style.
  Widget? _starSwitch(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    InstalledSeekStyle plugin,
  ) {
    if (!plugin.canBeFallback) return null;
    final shown = ref.watch(
      resolvedSeekStyleProvider.select((r) => r.shownFallback),
    );
    final holder = shown is DrawnPlugin && shown.plugin.installId == installId;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x2),
      child: KSwitchRow(
        title: Text(l10n.settingsSeekBarFallbackSwitch),
        subtitle: Text(
          holder
              ? l10n.settingsSeekBarFallbackSwitchOn
              : l10n.settingsSeekBarFallbackSwitchOff,
        ),
        value: holder,
        onChanged: holder
            ? null
            : (_) {
                final notifier = ref.read(seekFallbackChoiceProvider.notifier);
                final target = PluginFallback(installId);
                // Compared with the stored value, not the shown one.
                if (ref.read(seekFallbackChoiceProvider) != target) {
                  notifier.set(target);
                }
                showAppSnackBar(
                  context,
                  l10n.settingsSeekBarFallbackMoved(plugin.name),
                );
              },
      ),
    );
  }
}

/// The plugin's own colours as one or two small dots (primary, and secondary
/// when it differs). A role colour is drawn as the theme's.
class _Dots extends StatelessWidget {
  const _Dots(this.seekbar);

  final spec.SeekbarSpec seekbar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Color? of(spec.SkinColor? c) => switch (c) {
      spec.SkinRgbColor(:final rgb) => Color(0xFF000000 | rgb),
      spec.SkinRoleColor(:final role) => switch (role) {
        spec.SkinRole.primary => scheme.primary,
        spec.SkinRole.secondary => scheme.secondary,
        spec.SkinRole.tertiary => scheme.tertiary,
        spec.SkinRole.onSurface => scheme.onSurface,
        spec.SkinRole.onSurfaceVariant => scheme.onSurfaceVariant,
      },
      null => null,
    };
    final first = of(seekbar.primary);
    final second = of(seekbar.secondary);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (first != null) _dot(first, scheme),
        if (second != null && second != first) ...[
          const SizedBox(width: 2),
          _dot(second, scheme),
        ],
      ],
    );
  }

  Widget _dot(Color color, ColorScheme scheme) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: scheme.outlineVariant),
    ),
    child: const SizedBox.square(dimension: 12),
  );
}
