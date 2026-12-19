import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';

/// The ↺ of a customise sheet header: puts the whole style [tuningId] back at
/// its origin (every key, a plugin's colour included), with no question, then
/// says so in a SnackBar with "Hoàn tác" that puts the exact previous values
/// back. [name] is the style or plugin title, [plugin] picks the wording
/// ("gốc plugin" or "mặc định").
///
/// Writes go through `update`, which reads the state when the write happens.
/// Undo only applies while the style still has no stored change, so a later
/// edit of the user is never overwritten.
void resetSeekStyle(
  BuildContext context, {
  required String tuningId,
  required String name,
  required bool plugin,
  bool skin = false,
}) {
  final l10n = AppLocalizations.of(context);
  // The snack bar outlives the sheet: undo reads through the container.
  final container = ProviderScope.containerOf(context);
  final notifier = container.read(seekStyleTuningProvider.notifier);
  final previous = container.read(seekStyleTuningProvider).entryOf(tuningId);
  notifier.update((t) => t.withoutStyle(tuningId));
  KSheetToastHost.show(
    context,
    skin
        ? l10n.skinsSeekBarResetDone(name)
        : plugin
        ? l10n.settingsSeekBarResetPluginDone(name)
        : l10n.settingsSeekBarResetDone(name),
    actionLabel: l10n.settingsSeekBarColourUndo,
    onAction: () => notifier.update(
      (t) => t.entryOf(tuningId) == null ? t.withEntry(tuningId, previous) : t,
    ),
  );
}
