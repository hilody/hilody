import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_draw.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/domain/seek_style_tuning.dart';
import '../../../../playback/domain/skin_seek_style.dart';
import '../../../../playback/domain/skin_style_origin.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../plugins/domain/package/seekbar_spec.dart' as spec;
import 'seek_bar_preview_card.dart';
import 'seek_bar_preview_clock.dart';
import 'seek_bar_skin_actions.dart';
import 'seek_bar_skin_retry.dart';
import 'seek_bar_style_labels.dart';
import 'seek_bar_style_reset.dart';
import 'seek_bar_style_rows.dart';

/// Opens the customise sheet for the installed skin [installId] (bottom sheet
/// on mobile, side sheet on desktop). [pageContext] is the settings page's
/// context so 🗑 closes the sheet before running the remove flow there.
Future<void> showSeekBarSkinSheet(
  BuildContext pageContext, {
  required String installId,
  required SeekPreviewClock clock,
  FocusNode? returnFocus,
}) => showKAdaptiveSheet<void>(
  pageContext,
  returnFocus: returnFocus,
  builder: (_) => SeekBarSkinSheet(
    installId: installId,
    clock: clock,
    pageContext: pageContext,
  ),
);

/// "Tuỳ chỉnh · {skin}": live preview of the skin, description + subline,
/// Màu (own colours or the page's), base options with locked rows explained,
/// the ★ switch when eligible, header ↺ reset and bottom 🗑 remove. A scene
/// skin has a sentence in place of Màu and the options.
class SeekBarSkinSheet extends ConsumerWidget {
  const SeekBarSkinSheet({
    super.key,
    required this.installId,
    required this.clock,
    required this.pageContext,
  });

  final String installId;
  final SeekPreviewClock clock;
  final BuildContext pageContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final raw = ref.watch(
      installedSkinSeekStylesProvider.select((a) => a.value?.byId[installId]),
    );
    final failures = ref.watch(skinDecodeFailuresProvider);
    ref.listen(
      installedSkinSeekStylesProvider.select((a) => a.value?.byId[installId]),
      (previous, next) {
        if (previous != null && next == null && context.mounted) {
          final route = ModalRoute.of(context);
          if (route != null && route.isActive) {
            Navigator.of(context).removeRoute(route);
          }
        }
      },
    );
    if (raw == null) return const SizedBox.shrink();
    final skin = raw.applyingFailures(failures);
    final canRetryDecode =
        raw.unreadable == null && raw.spec != null && failures.isFailed(raw);
    final actions = ref.watch(seekBarSkinActionsProvider);
    final frame = Builder(
      builder: (context) => skin.isReadable
          ? _readable(context, ref, l10n, skin, actions)
          : _unreadable(
              context,
              ref,
              l10n,
              raw,
              skin,
              actions,
              canRetryDecode: canRetryDecode,
            ),
    );
    return KSheetToastHost(child: frame);
  }

  void _remove(
    BuildContext context,
    void Function(BuildContext context, String installId) onRemove,
  ) {
    Navigator.of(context).pop();
    if (pageContext.mounted) onRemove(pageContext, installId);
  }

  Widget _unreadable(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    InstalledSkinSeekStyle raw,
    InstalledSkinSeekStyle skin,
    SeekBarSkinActions actions, {
    required bool canRetryDecode,
  }) {
    final held = ref.watch(seekStyleChoiceProvider) == SkinSeekStyle(installId);
    final onRemove = actions.onRemoveSkin;
    return KCustomiseSheetFrame(
      title: l10n.settingsSeekBarCustomiseTitle(skin.name),
      closeTooltip: l10n.settingsSeekBarCustomiseClose,
      onClose: () => Navigator.of(context).maybePop(),
      removeTooltip: l10n.skinsSeekBarRemove,
      onRemove: onRemove == null ? null : () => _remove(context, onRemove),
      children: [
        const KGap(KSpace.x2),
        KInlineNotice(
          icon: KIcons.errorCircle,
          tone: KInlineNoticeTone.error,
          title: l10n.skinsSeekBarUnreadableTitle,
          message: switch (skin.unreadable) {
            UnreadableReason.packageMissing =>
              l10n.skinsSeekBarUnreadablePackageMissing,
            UnreadableReason.reinstallFromFile =>
              l10n.skinsSeekBarUnreadableReinstall,
            _ => l10n.skinsSeekBarUnreadableBroken,
          },
          actionLabel: canRetryDecode ? l10n.pluginsRetry : null,
          onAction: canRetryDecode ? () => retrySkinDecode(context, raw) : null,
        ),
        const KGap(KSpace.x3),
        Text(
          held
              ? l10n.skinsSeekBarUnreadableHeld(skin.name)
              : l10n.skinsSeekBarUnreadableNotUsable,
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
    InstalledSkinSeekStyle skin,
    SeekBarSkinActions actions,
  ) {
    final seekbar = skin.spec!;
    final origin = skinOrigin(seekbar);
    final tuning = ref.watch(seekStyleTuningProvider);
    final notifier = ref.read(seekStyleTuningProvider.notifier);
    final draw = seekStyleDrawOf(DrawnSkin(skin), tuning);
    final rows = SeekStyleRows.skin(
      l10n: l10n,
      skinOrigin: origin,
      installId: installId,
      tuning: tuning,
      write: (key, value) => notifier.update(
        (t) => origin.withValue(t, installId, key, value.name),
      ),
    );
    final changed = origin.changedKeys(tuning, installId).isNotEmpty;
    final author = skin.author;
    final base = seekBarSkinBaseTitle(l10n, skin);
    final onRemove = actions.onRemoveSkin;
    return KCustomiseSheetFrame(
      title: l10n.settingsSeekBarCustomiseTitle(skin.name),
      closeTooltip: l10n.settingsSeekBarCustomiseClose,
      onClose: () => Navigator.of(context).maybePop(),
      preview: SeekDemoBar.draw(
        clock: clock,
        draw: draw,
        skinBleed: seekSkinBleedCard,
      ),
      caption: skin.description.isEmpty ? null : skin.description,
      subline: author == null || author.isEmpty
          ? l10n.skinsSeekBarSubline(base)
          : l10n.skinsSeekBarSublineBy(base, author),
      resetTooltip: l10n.skinsSeekBarResetTooltip(skin.name),
      onReset: changed
          ? () => resetSeekStyle(
              context,
              tuningId: SkinStyleOrigin.tuningId(installId),
              name: skin.name,
              skin: true,
            )
          : null,
      removeTooltip: l10n.skinsSeekBarRemove,
      onRemove: onRemove == null ? null : () => _remove(context, onRemove),
      children: [
        if (skin.isScene) ...[
          _note(context, l10n.skinsSeekBarSceneNoTuning),
          if (!origin.ownColours)
            _note(context, l10n.skinsSeekBarColourRoleOnly),
        ] else ...[
          _colourRow(context, l10n, seekbar, origin, tuning, notifier),
          ...rows.build(),
        ],
        ?_starSwitch(context, ref, l10n, skin),
      ],
    );
  }

  Widget _note(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x2 + 2),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _colourRow(
    BuildContext context,
    AppLocalizations l10n,
    spec.SeekbarSpec seekbar,
    SkinStyleOrigin origin,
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
              l10n.skinsSeekBarColourRoleOnly,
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
          : l10n.skinsSeekBarColourOwnDesc,
      onChanged: (v) => notifier.update(
        (t) => origin.withValue(t, installId, 'colour', v ? 'mine' : 'plugin'),
      ),
      segments: [
        KSegment<bool>(
          value: false,
          label: l10n.skinsSeekBarColourOwn,
          leading: _SkinColourDots(seekbar),
        ),
        KSegment<bool>(value: true, label: l10n.settingsSeekBarColourMine),
      ],
    );
  }

  Widget? _starSwitch(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    InstalledSkinSeekStyle skin,
  ) {
    if (!skin.canBeFallback) return null;
    final shown = ref.watch(
      resolvedSeekStyleProvider.select((r) => r.shownFallback),
    );
    final holder = shown is DrawnSkin && shown.skin.installId == installId;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x2),
      child: KSwitchRow(
        horizontalPadding: 0,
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
                final target = SkinFallback(installId);
                if (ref.read(seekFallbackChoiceProvider) != target) {
                  notifier.set(target);
                }
                KSheetToastHost.show(
                  context,
                  l10n.settingsSeekBarFallbackMoved(skin.name),
                );
              },
      ),
    );
  }
}

class _SkinColourDots extends StatelessWidget {
  const _SkinColourDots(this.seekbar);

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
          const KGap(2),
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
