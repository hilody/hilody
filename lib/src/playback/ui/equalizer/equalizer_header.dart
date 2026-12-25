import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/equalizer.dart';
import '../../state/equalizer_editor.dart';
import 'equalizer_drags.dart';
import 'equalizer_preset_actions.dart';

/// ⋮: save, rename, delete. The last two are for the user's own presets.
class EqualizerMenuButton extends ConsumerWidget {
  const EqualizerMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return KMoreButton(
      header: true,
      tooltip: l10n.playbackEqMore,
      onPressed: ({required viaKeyboard}) {
        final state = ref.read(equalizerProvider);
        final presets = ref.read(equalizerPresetsProvider);
        EqualizerUserPreset? own;
        for (final p in presets) {
          if (p.id == state.preset) own = p;
        }
        final builtIn = EqualizerPreset.values.any(
          (p) => p.name == state.preset,
        );
        unawaited(
          showKLayeredMenu(
            context,
            viaKeyboard: viaKeyboard,
            root: KMenuPage(
              groups: [
                [
                  KMenuRow(
                    title: l10n.playbackEqSaveAs,
                    enabled: own == null && !builtIn,
                    onTap: () => unawaited(saveEqualizerPreset(context)),
                  ),
                  KMenuRow(
                    title: l10n.playbackEqRename,
                    enabled: own != null,
                    onTap: () =>
                        unawaited(renameEqualizerPreset(context, own!)),
                  ),
                  KMenuRow(
                    title: l10n.playbackEqDelete,
                    enabled: own != null,
                    danger: true,
                    onTap: () => deleteEqualizerPreset(context, own!),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The on / off switch of the whole equalizer.
class EqualizerSwitch extends ConsumerWidget {
  const EqualizerSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(equalizerProvider);
    // Its own node: without it a screen reader takes the whole page for the
    // switch.
    return Semantics(
      container: true,
      child: KSwitch(
        value: state.enabled,
        semanticLabel: AppLocalizations.of(context).playbackEqTitle,
        onChanged: (on) {
          ref.read(equalizerDragsProvider).cancel();
          ref
              .read(equalizerEditorProvider.notifier)
              .write(equalizerWith(state, preset: state.preset, enabled: on));
        },
      ),
    );
  }
}
