import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/system_audio.dart';
import '../../../platform/state/system_audio_provider.dart';
import '../../state/system_audio_state_provider.dart';
import 'sound_density.dart';
import 'sound_heading.dart';

/// Where the sound goes now (Android only): one row with the device, which
/// opens the system's own output picker. Nowhere else has this section.
class SoundOutputSection extends ConsumerWidget {
  const SoundOutputSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          onTap: () => _open(context, audio),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: density.rowMinHeight),
            child: KListRow(
              dense: density.dense,
              leading: Icon(shape.icon),
              title: Text(shape.title),
              subtitle: shape.subtitle == null ? null : Text(shape.subtitle!),
              trailing: const Icon(KIcons.openInNew),
              onTap: () => _open(context, audio),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _open(BuildContext context, SystemAudio audio) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = AppLocalizations.of(context).playbackOutputOpenFailed;
    if (await audio.openOutputSwitcher()) return;
    showAppSnackBarOn(messenger, failed);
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
