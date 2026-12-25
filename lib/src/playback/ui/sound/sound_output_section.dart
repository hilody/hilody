import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/system_audio.dart';
import '../../../platform/state/system_audio_provider.dart';
import '../../state/system_audio_state_provider.dart';
import 'sound_density.dart';
import 'sound_heading.dart';

/// Where the sound goes now (Android only): one row with the device, which
/// opens the system's own output picker. Nowhere else has this section.
class SoundOutputSection extends ConsumerStatefulWidget {
  const SoundOutputSection({super.key});

  @override
  ConsumerState<SoundOutputSection> createState() => _SoundOutputSectionState();
}

class _SoundOutputSectionState extends ConsumerState<SoundOutputSection> {
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    final audio = ref.watch(systemAudioProvider);
    final state = audio.available
        ? ref.watch(systemAudioStateProvider).value
        : null;
    if (!audio.available) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final density = SoundDensityScope.of(context);
    if (state == null) {
      // Not read yet: the heading and an empty row hold the height, so the
      // sheet does not grow while it is open.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SoundHeading(title: l10n.playbackSoundOutput),
          SizedBox(height: density.rowMinHeight),
        ],
      );
    }
    final shape = _OutputShape.of(l10n, state.output);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoundHeading(title: l10n.playbackSoundOutput),
        Semantics(
          button: true,
          label: l10n.playbackOutputSemantic(shape.title),
          excludeSemantics: true,
          onTap: () => _open(audio),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: density.rowMinHeight),
            child: KListRow(
              dense: density.dense,
              leading: Icon(shape.icon),
              title: Text(shape.title),
              subtitle: shape.subtitle == null ? null : Text(shape.subtitle!),
              trailing: const Icon(KIcons.openInNew),
              onTap: () => _open(audio),
            ),
          ),
        ),
        if (_failed)
          KErrorLine(
            l10n.playbackOutputOpenFailed,
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
          ),
      ],
    );
  }

  Future<void> _open(SystemAudio audio) async {
    if (_failed) setState(() => _failed = false);
    if (await audio.openOutputSwitcher() || !mounted) return;
    setState(() => _failed = true);
  }
}

/// What a row shows for an output: the icon by how it connects, the name (or a
/// plain word when there is none), and the kind under a name.
class _OutputShape {
  const _OutputShape(this.icon, this.title, this.subtitle);

  final IconData icon;
  final String title;
  final String? subtitle;

  factory _OutputShape.of(AppLocalizations l10n, SystemAudioOutput output) {
    final name = output.name?.trim();
    final named = name != null && name.isNotEmpty;
    switch (output.kind) {
      case SystemAudioOutputKind.speaker:
        return _OutputShape(
          KIcons.outputPhone,
          l10n.playbackOutputSpeaker,
          null,
        );
      case SystemAudioOutputKind.wired:
        return _OutputShape(
          KIcons.outputDevice,
          l10n.playbackOutputWired,
          null,
        );
      case SystemAudioOutputKind.bluetooth:
        return _kind(
          KIcons.outputBluetooth,
          l10n.playbackOutputBluetooth,
          name,
        );
      case SystemAudioOutputKind.usb:
        return _kind(KIcons.outputUsb, l10n.playbackOutputUsb, name);
      case SystemAudioOutputKind.hdmi:
        return _kind(KIcons.outputTv, l10n.playbackOutputHdmi, name);
      case SystemAudioOutputKind.other:
        return _OutputShape(
          KIcons.volume,
          named ? name : l10n.playbackOutputOther,
          null,
        );
    }
  }

  static _OutputShape _kind(IconData icon, String kind, String? name) =>
      name == null || name.isEmpty
      ? _OutputShape(icon, kind, null)
      : _OutputShape(icon, name, kind);
}
