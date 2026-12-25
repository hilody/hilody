import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/equalizer_editor.dart';
import '../equalizer/equalizer_labels.dart';
import '../equalizer/equalizer_page.dart';
import 'sound_density.dart';

/// "Equalizer · Rock" with a chevron: opens the equalizer over the sheet or
/// panel.
class SoundEqualizerRow extends ConsumerWidget {
  const SoundEqualizerRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final density = SoundDensityScope.of(context);
    final value = equalizerEntryValue(
      l10n,
      ref.watch(equalizerProvider),
      ref.watch(equalizerPresetsProvider),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: density.rowMinHeight),
      child: KListRow(
        dense: density.dense,
        leading: const Icon(KIcons.equalizer),
        title: Text(l10n.playbackEqEntry(value)),
        trailing: const Icon(KIcons.chevronRight),
        onTap: () => showEqualizer(context),
      ),
    );
  }
}
