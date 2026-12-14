import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/playback_settings_providers.dart';
import 'replay_gain_label.dart';
import 'sound_density.dart';

/// "ReplayGain · By album" with a chevron: leads to the settings, where the
/// mode is changed. [onTap] is given by whoever opened the sheet.
class SoundReplayGainRow extends ConsumerWidget {
  const SoundReplayGainRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final mode = ref.watch(replayGainModeProvider);
    final density = SoundDensityScope.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: density.rowMinHeight),
      child: KListRow(
        dense: density.dense,
        leading: const Icon(KIcons.replayGain),
        title: Text(
          l10n.playbackSoundReplayGain(replayGainModeLabel(l10n, mode)),
        ),
        trailing: const Icon(KIcons.chevronRight),
        onTap: onTap,
      ),
    );
  }
}
