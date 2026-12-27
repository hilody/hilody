import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/skin_seek_style.dart';
import '../../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import 'seek_bar_skin_actions.dart';
import 'seek_bar_skin_retry.dart';

/// What a tap on an unreadable skin's card opens: why it cannot be read, and
/// remove, close, try again. Nothing is chosen. [pageContext] is the settings
/// page's, for the flows that run after the dialog closed.
Future<void> showSeekBarSkinUnreadableDialog(
  BuildContext pageContext, {
  required String installId,
  FocusNode? returnFocus,
}) => showKDialog<void>(
  pageContext,
  returnFocus: returnFocus,
  builder: (_) =>
      _UnreadableSkinDialog(installId: installId, pageContext: pageContext),
);

class _UnreadableSkinDialog extends ConsumerWidget {
  const _UnreadableSkinDialog({
    required this.installId,
    required this.pageContext,
  });

  final String installId;
  final BuildContext pageContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final raw = ref.watch(
      installedSkinSeekStylesProvider.select((a) => a.value?.byId[installId]),
    );
    final failures = ref.watch(skinDecodeFailuresProvider);
    // Removed, or read again, from elsewhere: there is nothing left to say.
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
    final held = ref.watch(seekStyleChoiceProvider) == SkinSeekStyle(installId);
    final onRemove = ref.watch(seekBarSkinActionsProvider).onRemoveSkin;
    final reason = switch (skin.unreadable) {
      UnreadableReason.packageMissing =>
        l10n.skinsSeekBarUnreadablePackageMissing,
      UnreadableReason.reinstallFromFile =>
        l10n.skinsSeekBarUnreadableReinstall,
      _ => l10n.skinsSeekBarUnreadableBroken,
    };
    return AlertDialog(
      title: Text(l10n.skinsSeekBarUnreadableDialogTitle(skin.name)),
      content: Text(
        '$reason\n\n'
        '${held ? l10n.skinsSeekBarUnreadableHeld(skin.name) : l10n.skinsSeekBarUnreadableNotUsable}',
      ),
      actions: [
        SizedBox(
          width: double.maxFinite,
          child: Wrap(
            alignment: onRemove == null
                ? WrapAlignment.end
                : WrapAlignment.spaceBetween,
            runSpacing: KSpace.x2,
            children: [
              if (onRemove != null)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  onPressed: () {
                    Navigator.of(context).pop();
                    if (pageContext.mounted) onRemove(pageContext, installId);
                  },
                  child: Text(l10n.skinsSeekBarRemove),
                ),
              Wrap(
                spacing: KSpace.x2,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.skinsSeekBarUnreadableClose),
                  ),
                  if (canRetrySkinDecode(raw, failures))
                    FilledButton(
                      autofocus: true,
                      onPressed: () {
                        Navigator.of(context).pop();
                        if (pageContext.mounted) {
                          retrySkinDecode(pageContext, raw);
                        }
                      },
                      child: Text(l10n.pluginsRetry),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
