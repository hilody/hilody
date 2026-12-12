import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/now_playing_panel.dart';
import '../playback_settings_link.dart';
import 'sound_density.dart';
import 'sound_output_section.dart';
import 'sound_replay_gain_row.dart';
import 'sound_speed_binding.dart';
import 'sound_volume_section.dart';

/// Opens the sound sheet: a bottom sheet over the whole window, also on wide
/// mobile windows. It has no close button; it closes by drag, Back or a tap
/// on the scrim. [returnFocus] gets focus back when it closes.
Future<void> showSoundSheet(BuildContext context, {FocusNode? returnFocus}) =>
    showKSheet<void>(
      context,
      alwaysBottom: true,
      returnFocus: returnFocus,
      builder: (_) => const SoundSheet(),
    );

/// Content of the sound sheet: volume, speed, output (Android) and the
/// ReplayGain line. The title stays put; the rest scrolls when the sheet is
/// taller than its limit (large text, landscape, the keyboard).
class SoundSheet extends ConsumerStatefulWidget {
  const SoundSheet({super.key});

  @override
  ConsumerState<SoundSheet> createState() => _SoundSheetState();
}

class _SoundSheetState extends ConsumerState<SoundSheet> {
  bool _leaving = false;

  /// ReplayGain: closes the sheet and Now Playing, then opens the settings.
  /// A second tap while that happens does nothing.
  void _openSettings() {
    if (_leaving) return;
    _leaving = true;
    // Taken first: the sheet's context is gone once it pops.
    final router = GoRouter.of(context);
    final panel = ref.read(nowPlayingPanelProvider.notifier);
    Navigator.of(context).pop();
    panel.close();
    router.go(playbackSoundSettingsLocation);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final divider = theme.colorScheme.outlineVariant;
    return SoundDensityScope(
      density: SoundDensity.sheet,
      child: Semantics(
        explicitChildNodes: true,
        scopesRoute: true,
        namesRoute: true,
        label: AppLocalizations.of(context).playbackSoundTitle,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 4),
              child: Semantics(
                header: true,
                child: Text(
                  AppLocalizations.of(context).playbackSoundTitle,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SoundVolumeSection(),
                    const SoundSpeedBinding(),
                    const SoundOutputSection(),
                    Container(
                      height: 1,
                      margin: const EdgeInsets.only(top: 12, bottom: 4),
                      color: divider,
                    ),
                    SoundReplayGainRow(onTap: _openSettings),
                    const SizedBox(height: KSpace.x2),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
