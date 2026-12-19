import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/domain/seek_skin_random.dart';
import '../../../playback/domain/seek_style_choice.dart';
import '../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../playback/state/seek_bar_style_provider.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../../settings/ui/appearance/seek_bar_removal_reset.dart';

/// Skins whose removal flow is currently active, per container (prevents
/// stacking two dialogs for the same skin).
final _running = Expando<Set<String>>('removeSkinFlow');

/// Asks for confirmation, removes skin [installId], resets the style / ★
/// setting if it still names [installId] (the resolver also falls back), and
/// shows a SnackBar. Returns true when the skin was removed.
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
  final chosenBefore =
      container.read(seekStyleChoiceProvider) == SkinSeekStyle(installId);
  final fallbackBefore =
      container.read(seekFallbackChoiceProvider) == SkinFallback(installId);

  final previewNote = seekRemovalNote(
    l10n,
    chosen: chosenBefore,
    fallback: fallbackBefore,
  );
  final randomWillTurnOff = _wouldTurnOffRandomOnRemoval(container, installId);
  final bodyParts = [
    l10n.skinsRemoveBody,
    ?previewNote,
    if (randomWillTurnOff) l10n.skinsRemoveRandomOff,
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

  final reset = await resetSeekBarAfterRemoval(container, installId: installId);
  final note = seekRemovalNote(
    l10n,
    chosen: reset.chosen,
    fallback: reset.fallback,
  );
  showAppSnackBarOn(
    messenger,
    note == null ? l10n.skinsRemoved(name) : l10n.skinsRemovedNote(name, note),
  );
  return true;
}

bool _wouldTurnOffRandomOnRemoval(
  ProviderContainer container,
  String installId,
) {
  if (!container.read(seekSkinRandomProvider)) return false;
  if (container.read(seekSkinRandomBuiltinsProvider)) return false;
  final installedAsync = container.read(installedSkinSeekStylesProvider);
  if (!installedAsync.hasValue || installedAsync.hasError) return false;
  final installed = installedAsync.requireValue;
  final failures = container
      .read(skinDecodeFailuresProvider)
      .reconciled(installed.byId);
  final remaining = readableRandomSkins(
    installed,
    failures,
  ).where((s) => s.installId != installId).length;
  return !canEnableRandomSeekStyle(
    readableSkinCount: remaining,
    includeBuiltins: false,
  );
}
