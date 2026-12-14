import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/volume_controls.dart';
import '../volume_control.dart';
import '../volume_icon.dart';

/// A key step reveals the track even at either limit, where the level itself
/// cannot change. Pointer and wheel changes never send this signal.
final volumeKeyStepsProvider =
    NotifierProvider.autoDispose<VolumeKeySteps, int>(VolumeKeySteps.new);

class VolumeKeySteps extends Notifier<int> {
  @override
  int build() => 0;

  void step(int direction) {
    unawaited(ref.read(volumeControlsProvider.notifier).stepBy(direction));
    state++;
  }
}

/// The desktop header's speaker and inline hover slider. The header owns
/// panel placement, pinning and the focus node shared across openings.
class SoundButton extends ConsumerStatefulWidget {
  const SoundButton({
    super.key,
    required this.focusNode,
    required this.onOpen,
    required this.panelOpen,
    required this.onReveal,
  });

  final FocusNode focusNode;
  final ValueChanged<bool> onOpen;
  final bool panelOpen;
  final ValueChanged<bool> onReveal;

  @override
  ConsumerState<SoundButton> createState() => _SoundButtonState();
}

class _SoundButtonState extends ConsumerState<SoundButton> {
  static const _linger = Duration(milliseconds: 300);
  final _pressed = <int>{};
  bool _inside = false;
  bool _open = false;
  Timer? _hide;

  void _setOpen(bool value) {
    _hide?.cancel();
    if (_open == value) return;
    setState(() => _open = value);
    widget.onReveal(value);
  }

  void _closeLater([Duration delay = _linger]) {
    if (!_open || _inside || _pressed.isNotEmpty) return;
    _hide?.cancel();
    _hide = Timer(delay, () => _setOpen(false));
  }

  void _release(PointerEvent event) {
    _pressed.remove(event.pointer);
    _closeLater();
  }

  @override
  void didUpdateWidget(SoundButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.panelOpen && !oldWidget.panelOpen) {
      _inside = false;
      _setOpen(false);
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    if (_open) widget.onReveal(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(volumeKeyStepsProvider, (_, _) {
      if (widget.panelOpen) return;
      _setOpen(true);
      // Count from the frame that actually reveals the track, including
      // when repeated keys arrive during the same frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeLater(const Duration(seconds: 1));
      });
      WidgetsBinding.instance.scheduleFrame();
    });
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(volumeViewProvider);
    final label = !view.known
        ? l10n.playbackVolume
        : view.muted
        ? l10n.playbackVolumeMuted
        : l10n.playbackVolumeLevel(view.percent);
    return MouseRegion(
      onEnter: (_) {
        if (widget.panelOpen) return;
        _inside = true;
        _setOpen(true);
      },
      onExit: (_) {
        _inside = false;
        _closeLater();
      },
      child: Listener(
        onPointerDown: (event) {
          _pressed.add(event.pointer);
          _hide?.cancel();
        },
        onPointerUp: _release,
        onPointerCancel: _release,
        child: VolumeWheel(
          child: KInlineReveal(
            open: _open,
            width: VolumeControl.sliderWidth,
            minWidth: KLayout.minTarget,
            buttonWidth: KIconButton.defaultWidth,
            button: KContextRegion(
              longPressOpens: false,
              onOpen: (position) {
                if (position != null && view.enabled) {
                  unawaited(
                    ref.read(volumeControlsProvider.notifier).toggleMute(),
                  );
                }
              },
              child: ViaKeyboardTracker(
                builder: (_, viaKeyboard) => KIconButton(
                  focusNode: widget.focusNode,
                  icon: volumeIconFor(view),
                  padding: const EdgeInsets.all(KSpace.x2),
                  tooltip: label,
                  onPressed: () => widget.onOpen(viaKeyboard()),
                ),
              ),
            ),
            child: const SizedBox(
              height: KLayout.minTargetDesktop,
              child: DesktopVolumeSlider(),
            ),
          ),
        ),
      ),
    );
  }
}
