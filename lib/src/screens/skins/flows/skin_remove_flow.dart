import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../../../plugins/state/skins/skin_views_provider.dart';
import '../parts/skin_part_screen.dart';

/// Skins whose removal flow is currently active, per container (prevents
/// stacking two dialogs for the same skin).
final _running = Expando<Set<String>>('removeSkinFlow');

/// Asks for confirmation, removes skin [installId], resets the settings of each
/// part that still names it, and shows a SnackBar. Returns true when the skin was removed.
///
/// The random-off rule runs automatically in `seekRandomStateProvider` when
/// removing a skin leaves fewer than two readable skins.
Future<bool> removeSkinFlow(
  BuildContext context,
  SkinOps ops, {
  required String installId,
  required String name,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final busy = _running[container] ??= {};
  if (!busy.add(installId)) return false;
  try {
    return await _removeFlow(context, container, ops, installId, name);
  } finally {
    busy.remove(installId);
  }
}

Future<bool> _removeFlow(
  BuildContext context,
  ProviderContainer container,
  SkinOps ops,
  String installId,
  String name,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final plans = [
    for (final part in skinPartScreens) part.planRemoval(container, installId),
  ];
  final bothParts =
      container
          .read(installedSkinsProvider)
          .value
          ?.where((v) => v.installId == installId)
          .firstOrNull
          ?.manifest
          ?.parts
          .length ==
      skinPartScreens.length;
  final bodyParts = [
    bothParts ? l10n.skinsRemoveBodyBoth : l10n.skinsRemoveBody,
    for (final plan in plans) ?plan.note(l10n),
    if (plans.any((p) => p.turnsRandomOff)) l10n.skinsRemoveRandomOff,
  ];
  final confirmed = await confirmAction(
    context,
    title: l10n.skinsRemoveTitle(name),
    message: bodyParts.join(' '),
    confirmLabel: l10n.skinsRemoveConfirm,
    destructive: true,
  );
  if (!confirmed) return false;

  final result = await ops.remove(installId);
  final gone =
      result == RemoveResult.removed ||
      result == RemoveResult.alreadyRemoved ||
      result == RemoveResult.missing;
  if (!gone) {
    showAppSnackBarOn(messenger, l10n.skinsRemoveFailed(name));
    return false;
  }

  final notes = [for (final plan in plans) ?(await plan.apply())(l10n)];
  showAppSnackBarOn(
    messenger,
    notes.isEmpty
        ? l10n.skinsRemoved(name)
        : l10n.skinsRemovedNote(name, notes.join(' ')),
  );
  return true;
}
