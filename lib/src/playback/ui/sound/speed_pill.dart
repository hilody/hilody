import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/playback_speed.dart';
import '../../state/playback_settings_providers.dart';
import 'sound_format.dart';

/// A second anchor for the header's sound panel while speed differs from 1×.
class SpeedPill extends ConsumerWidget {
  const SpeedPill({super.key, required this.focusNode, required this.onOpen});

  final FocusNode focusNode;
  final ValueChanged<bool> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final speed = ref.watch(speedProvider);
    if (speed == PlaybackSpeed.normal) return const SizedBox.shrink();
    final label = formatSpeed(context, speed);
    return KIconButton.yieldSpace(
      child: ViaKeyboardTracker(
        builder: (_, viaKeyboard) => KPill(
          focusNode: focusNode,
          icon: KIcons.speed,
          label: label,
          tooltip: AppLocalizations.of(context).playbackSoundOpenSpeed(label),
          onPressed: () => onOpen(viaKeyboard()),
        ),
      ),
    );
  }
}
