import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/equalizer.dart';
import '../../state/equalizer_editor.dart';
import 'equalizer_drags.dart';
import 'equalizer_name_dialog.dart';

/// Saves the levels in use as a preset of the user and selects it.
Future<void> saveEqualizerPreset(BuildContext context) async {
  final container = ProviderScope.containerOf(context);
  final name = await askEqualizerName(
    context,
    title: AppLocalizations.of(context).playbackEqSaveTitle,
    others: container.read(equalizerPresetsProvider),
  );
  if (name == null || !context.mounted) return;
  final state = container.read(equalizerProvider);
  final preset = EqualizerUserPreset(
    id: 'user-${DateTime.now().microsecondsSinceEpoch}',
    name: name,
    gains: state.gains,
  );
  unawaited(
    container.read(equalizerPresetsProvider.notifier).set([
      ...container.read(equalizerPresetsProvider),
      preset,
    ]),
  );
  unawaited(
    container
        .read(equalizerProvider.notifier)
        .set(equalizerWith(state, preset: preset.id)),
  );
}

Future<void> renameEqualizerPreset(
  BuildContext context,
  EqualizerUserPreset preset,
) async {
  final container = ProviderScope.containerOf(context);
  final name = await askEqualizerName(
    context,
    title: AppLocalizations.of(context).playbackEqRenameTitle,
    initial: preset.name,
    others: [
      for (final p in container.read(equalizerPresetsProvider))
        if (p.id != preset.id) p,
    ],
  );
  if (name == null) return;
  unawaited(
    container.read(equalizerPresetsProvider.notifier).set([
      for (final p in container.read(equalizerPresetsProvider))
        p.id == preset.id
            ? EqualizerUserPreset(id: p.id, name: name, gains: p.gains)
            : p,
    ]),
  );
}

/// Removes the preset at once; the sound stays, now "edited". Undo brings
/// back the preset, the levels and the selection.
void deleteEqualizerPreset(BuildContext context, EqualizerUserPreset preset) {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context);
  final presets = container.read(equalizerPresetsProvider);
  final at = presets.indexWhere((p) => p.id == preset.id);
  if (at < 0) return;
  final before = container.read(equalizerProvider);
  unawaited(
    container.read(equalizerPresetsProvider.notifier).set([
      for (final p in presets)
        if (p.id != preset.id) p,
    ]),
  );
  if (before.preset == preset.id) {
    unawaited(
      container
          .read(equalizerProvider.notifier)
          .set(equalizerWith(before, preset: null)),
    );
  }
  showAppSnackBar(
    context,
    l10n.playbackEqDeleted(preset.name),
    actionLabel: l10n.playbackEqUndo,
    onAction: () {
      container.read(equalizerDragsProvider).cancel();
      final now = [...container.read(equalizerPresetsProvider)];
      if (now.any((p) => p.id == preset.id)) return;
      // There is one headphone preset: the restored one replaces a later pick.
      if (isHeadphonePreset(preset.id)) {
        now.removeWhere((p) => isHeadphonePreset(p.id));
      }
      now.insert(at.clamp(0, now.length), preset);
      unawaited(container.read(equalizerPresetsProvider.notifier).set(now));
      final state = container.read(equalizerProvider);
      unawaited(
        container
            .read(equalizerProvider.notifier)
            .set(
              equalizerWith(state, preset: before.preset, gains: before.gains),
            ),
      );
    },
  );
}
