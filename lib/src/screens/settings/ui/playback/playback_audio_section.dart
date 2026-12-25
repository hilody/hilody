import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/replay_gain.dart';
import '../../../../platform/state/system_audio_provider.dart';
import '../../../../playback/state/equalizer_editor.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/playback_settings_providers.dart';
import '../../../../playback/ui/equalizer/equalizer_labels.dart';
import '../../../../playback/ui/equalizer/equalizer_page.dart';
import '../../../../playback/ui/sound/replay_gain_label.dart';
import '../soon_row.dart';

/// The sound block: the own-volume switch (where the system has a volume of
/// its own), output device (desktop, soon), the equalizer and the ReplayGain
/// rows.
/// Preamp and clipping are dimmed while ReplayGain is off. Every change is
/// written at once.
class PlaybackAudioSection extends ConsumerStatefulWidget {
  const PlaybackAudioSection({super.key, required this.desktop});

  final bool desktop;

  @override
  ConsumerState<PlaybackAudioSection> createState() =>
      _PlaybackAudioSectionState();
}

class _PlaybackAudioSectionState extends ConsumerState<PlaybackAudioSection> {
  final _modeKey = GlobalKey();
  final _preampKey = GlobalKey();

  String? _modeDesc(AppLocalizations l10n, ReplayGainMode mode) =>
      switch (mode) {
        ReplayGainMode.off => null,
        ReplayGainMode.track => l10n.settingsPlaybackReplayGainTrackDesc,
        ReplayGainMode.album => l10n.settingsPlaybackReplayGainAlbumDesc,
        ReplayGainMode.auto => l10n.settingsPlaybackReplayGainAutoDesc,
      };

  Future<void> _pickMode(AppLocalizations l10n, ReplayGainMode current) async {
    final notifier = ref.read(replayGainModeProvider.notifier);
    final chosen = await showSelectionPicker<ReplayGainMode>(
      context,
      anchor: _modeKey,
      anchorAlign: KAnchorAlign.end,
      title: Text(l10n.settingsPlaybackReplayGain),
      header: _PickerCaption(l10n.settingsPlaybackReplayGainCaption),
      selected: current,
      options: [
        for (final mode in ReplayGainMode.values)
          SelectionOption(
            value: mode,
            title: Text(replayGainModeLabel(l10n, mode)),
            subtitle: _modeDesc(l10n, mode) == null
                ? null
                : Text(_modeDesc(l10n, mode)!),
          ),
      ],
    );
    if (chosen != null) await notifier.set(chosen);
  }

  Future<void> _pickPreamp(AppLocalizations l10n, double current) async {
    final notifier = ref.read(replayGainPreampProvider.notifier);
    final chosen = await showSelectionPicker<double>(
      context,
      anchor: _preampKey,
      anchorAlign: KAnchorAlign.end,
      title: Text(l10n.settingsPlaybackPreamp),
      header: _PickerCaption(l10n.settingsPlaybackPreampCaption),
      selected: current,
      options: [
        for (final db in replayGainPreampPresets)
          SelectionOption(
            value: db,
            title: Text(formatDb(db)),
            subtitle: db == 0 ? Text(l10n.settingsPlaybackPreampDefault) : null,
          ),
      ],
    );
    if (chosen != null) await notifier.set(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final mode = ref.watch(replayGainModeProvider);
    // The setting decoder already snaps a stored value to a preset.
    final preamp = snapReplayGainPreamp(ref.watch(replayGainPreampProvider));
    final clipping = ref.watch(replayGainPreventClippingProvider);
    final active = mode != ReplayGainMode.off;
    final hasSystemVolume = ref.watch(systemAudioProvider).available;
    return SetupSection(
      title: Text(l10n.settingsPlaybackBlockSound),
      children: [
        if (hasSystemVolume)
          KSwitchRow(
            leading: const Icon(KIcons.ownVolume),
            title: Text(l10n.settingsPlaybackOwnVolume),
            subtitle: Text(l10n.settingsPlaybackOwnVolumeDesc),
            switchLabel: l10n.settingsPlaybackOwnVolume,
            value: ref.watch(ownVolumeSettingProvider),
            // Through the controller: the engine's level has to follow.
            onChanged: (v) =>
                ref.read(playerControllerProvider).setOwnVolume(v),
          ),
        if (widget.desktop)
          SoonRow(
            icon: KIcons.outputDevice,
            title: Text(l10n.settingsPlaybackOutputDevice),
            desc: l10n.settingsPlaybackAuto,
          ),
        SetupValueRow(
          icon: KIcons.equalizer,
          title: Text(l10n.playbackEqTitle),
          value: Text(
            equalizerEntryValue(
              l10n,
              ref.watch(equalizerProvider),
              ref.watch(equalizerPresetsProvider),
            ),
          ),
          onTap: () => showEqualizer(context),
        ),
        SetupValueRow(
          anchorKey: _modeKey,
          icon: KIcons.replayGain,
          title: Text(l10n.settingsPlaybackReplayGain),
          value: Text(replayGainModeLabel(l10n, mode)),
          onTap: () => _pickMode(l10n, mode),
        ),
        KDependentRows(
          visible: active,
          child: Column(
            children: [
              SetupValueRow(
                anchorKey: _preampKey,
                icon: KIcons.preamp,
                title: Text(l10n.settingsPlaybackPreamp),
                value: Text(formatDb(preamp)),
                onTap: () => _pickPreamp(l10n, preamp),
              ),
              KSwitchRow(
                leading: const Icon(KIcons.clipping),
                title: Text(l10n.settingsPlaybackClipping),
                subtitle: Text(l10n.settingsPlaybackClippingDesc),
                switchLabel: l10n.settingsPlaybackClipping,
                value: clipping,
                onChanged: (v) =>
                    ref.read(replayGainPreventClippingProvider.notifier).set(v),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The visible caption under a picker title (no ⓘ in pickers).
class _PickerCaption extends StatelessWidget {
  const _PickerCaption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    child: Text(text),
  );
}
