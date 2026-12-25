import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/silence_resume_limits.dart';
import '../../../../playback/state/playback_settings_providers.dart';
import '../../../../playback/ui/playback_settings_link.dart';

/// Pause at zero and how long raising the volume can restart playback.
class SilenceRows extends ConsumerStatefulWidget {
  const SilenceRows({super.key});

  @override
  ConsumerState<SilenceRows> createState() => _SilenceRowsState();
}

class _SilenceRowsState extends ConsumerState<SilenceRows> {
  final _anchor = GlobalKey();

  String _label(AppLocalizations l10n, int minutes) => switch (minutes) {
    0 => l10n.settingsPlaybackResumeAfterSilenceNever,
    -1 => l10n.settingsPlaybackResumeAfterSilenceAlways,
    60 => l10n.settingsPlaybackResumeAfterSilenceHour,
    _ => l10n.settingsPlaybackResumeAfterSilenceMinutes(minutes),
  };

  Future<void> _open(AppLocalizations l10n, int current) {
    return showSliderSheet(
      context,
      anchor: _anchor,
      anchorAlign: KAnchorAlign.end,
      title: Text(l10n.settingsPlaybackResumeAfterSilence),
      sliders: [
        KStopSliderSpec<int>(
          stops: silenceResumeStops,
          value: current,
          liveLabel: (minutes) => _label(l10n, minutes),
          minLabel: _label(l10n, silenceResumeStops.first),
          maxLabel: _label(l10n, silenceResumeStops.last),
          onCommitted: ref.read(resumeAfterSilenceMinProvider.notifier).set,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final on = ref.watch(pauseAtSilenceProvider);
    final minutes = ref.watch(resumeAfterSilenceMinProvider);
    return Column(
      children: [
        // Its own reveal target: the pause notice leads to this row.
        KRevealTarget(
          id: playbackSettingsSilenceSection,
          child: Builder(
            builder: (context) => SetupCardPulse(
              animation: SetupSectionPulse.maybeOf(context)!,
              radius: KRadius.xs,
              child: KSwitchRow(
                leading: const Icon(KIcons.volumeOff),
                title: Text(l10n.settingsPlaybackPauseAtSilence),
                subtitle: Text(l10n.settingsPlaybackPauseAtSilenceDesc),
                switchLabel: l10n.settingsPlaybackPauseAtSilence,
                value: on,
                onChanged: (v) =>
                    ref.read(pauseAtSilenceProvider.notifier).set(v),
              ),
            ),
          ),
        ),
        KDependentRows(
          visible: on,
          child: SetupValueRow(
            anchorKey: _anchor,
            icon: KIcons.volume,
            title: Text(l10n.settingsPlaybackResumeAfterSilence),
            value: Text(_label(l10n, minutes)),
            onTap: () => _open(l10n, minutes),
          ),
        ),
      ],
    );
  }
}
