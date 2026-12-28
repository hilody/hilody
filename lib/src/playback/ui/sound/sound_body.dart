import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/ui/leave_root_pages.dart';
import '../../state/now_playing_panel.dart';
import '../playback_settings_link.dart';
import 'sound_density.dart';
import 'sound_equalizer_row.dart';
import 'sound_output_section.dart';
import 'sound_replay_gain_row.dart';
import 'sound_speed_binding.dart';
import 'sound_volume_section.dart';

/// Content shared by the sound sheet and the sound panel: the title, then
/// volume, speed, output (Android), the equalizer and the ReplayGain lines.
/// The title stays put; the rest scrolls when the container is shorter than the
/// content (large text, landscape, a short window).
///
/// [density] decides every size. [volumeAutofocus] puts keyboard focus on the
/// volume slider, ring shown (a panel opened with the keyboard). [onLeave] runs
/// when the ReplayGain line sends the user to the settings, just before the
/// container closes, so its opener does not give focus back to a page that is
/// going away.
class SoundBody extends ConsumerStatefulWidget {
  const SoundBody({
    super.key,
    required this.density,
    this.volumeAutofocus = false,
    this.onLeave,
    this.output = const SoundOutputSection(),
  });

  final SoundDensity density;
  final bool volumeAutofocus;
  final VoidCallback? onLeave;
  final Widget output;

  @override
  ConsumerState<SoundBody> createState() => _SoundBodyState();
}

class _SoundBodyState extends ConsumerState<SoundBody> {
  bool _leaving = false;

  /// ReplayGain: closes the container and Now Playing, then opens the
  /// settings. A second tap while that happens does nothing.
  void _openSettings() {
    // Back, Esc or the scrim may already be closing the container.
    if (_leaving || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    _leaving = true;
    widget.onLeave?.call();
    // Taken first: this context is gone once the route pops.
    final router = GoRouter.of(context);
    final panel = ref.read(nowPlayingPanelProvider.notifier);
    Navigator.of(context).pop();
    fromShell(router, () {
      panel.close();
      router.go(playbackSoundSettingsLocation);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final density = widget.density;
    final title = AppLocalizations.of(context).playbackSoundTitle;
    return SoundDensityScope(
      density: density,
      child: Semantics(
        explicitChildNodes: true,
        scopesRoute: true,
        namesRoute: true,
        label: title,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: density.titlePadding,
              child: Semantics(
                header: true,
                child: kModalTitleRow(
                  context,
                  Text(title, style: density.titleStyle(theme)),
                  compact: density.dense,
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SoundVolumeSection(autofocusSlider: widget.volumeAutofocus),
                    const SoundSpeedBinding(),
                    widget.output,
                    Container(
                      height: 1,
                      margin: EdgeInsets.only(
                        top: density.dividerTop,
                        bottom: 4,
                      ),
                      color: theme.colorScheme.outlineVariant,
                    ),
                    const SoundEqualizerRow(),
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
