import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/domain/seek_bar_style.dart';
import '../../../playback/domain/seek_style_choice.dart';
import '../../../playback/state/seek_bar_style_provider.dart';
import '../../../plugins/state/skins/skin_ops.dart';

final _log = Logger('skin_remove');

/// Skins whose removal flow is currently active, per container (prevents
/// stacking two dialogs for the same skin).
final _running = Expando<Set<String>>('removeSkinFlow');

/// Asks for confirmation, removes skin [installId], resets the style / ★
/// setting if it still names [installId] (the resolver also falls back), and
/// shows a SnackBar. Returns true when the skin was removed.
///
/// The random-off rule lives in phase 4b; this flow handles only the single
/// style choice and ★ fallback.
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

  final bodyParts = [
    l10n.skinsRemoveBody,
    if (chosenBefore) l10n.pluginsRemoveSeekBars,
    if (fallbackBefore) l10n.pluginsRemoveSeekStar,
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

  final note = await _resetIfStillSelected(container, l10n, installId);
  showAppSnackBarOn(
    messenger,
    note == null ? l10n.skinsRemoved(name) : l10n.skinsRemovedNote(name, note),
  );
  return true;
}

/// Re-reads the settings right before each write so a change made while the
/// confirmation dialog was open is never clobbered.
Future<String?> _resetIfStillSelected(
  ProviderContainer container,
  AppLocalizations l10n,
  String installId,
) async {
  Future<bool> attempt(String what, Future<void> Function() write) async {
    try {
      await write();
      return true;
    } on Object catch (error) {
      _log.warning('Could not reset $what after skin removal: $error');
      return false;
    }
  }

  var resetChosen = false;
  var resetFallback = false;
  if (container.read(seekStyleChoiceProvider) == SkinSeekStyle(installId)) {
    resetChosen = await attempt(
      'seek bar style',
      () => container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars)),
    );
  }
  if (container.read(seekFallbackChoiceProvider) == SkinFallback(installId)) {
    resetFallback = await attempt(
      'seek bar fallback',
      () => container
          .read(seekFallbackChoiceProvider.notifier)
          .set(const BuiltinFallback(SeekBarFallback.flat)),
    );
  }
  await attempt(
    'skin tuning',
    () => container
        .read(seekStyleTuningProvider.notifier)
        .update((t) => t.withoutStyle('$seekSkinPrefix$installId')),
  );

  final notes = [
    if (resetChosen) l10n.pluginsRemoveSeekBars,
    if (resetFallback) l10n.pluginsRemoveSeekStar,
  ];
  return notes.isEmpty ? null : notes.join(' ');
}
