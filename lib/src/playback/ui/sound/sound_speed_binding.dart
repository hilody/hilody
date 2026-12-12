import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/playback_providers.dart';
import '../../state/playback_settings_providers.dart';
import 'sound_speed_section.dart';

final _log = Logger('sound_speed');

/// Connects [SoundSpeedSection] to the global speed. It keeps the speed the
/// user asked for while a command is under way (a busy command chain must not
/// make the thumb jump back, and a key held down must not lose a step): every
/// change is sent as an absolute speed in order, and the last wanted one is
/// what the section shows meanwhile. When no command is left the setting is
/// the truth again, whatever it says (a failed or overridden command never
/// leaves the number stuck).
class SoundSpeedBinding extends ConsumerStatefulWidget {
  const SoundSpeedBinding({super.key, this.lockedReason});

  final String? lockedReason;

  @override
  ConsumerState<SoundSpeedBinding> createState() => _SoundSpeedBindingState();
}

class _SoundSpeedBindingState extends ConsumerState<SoundSpeedBinding> {
  /// Taken now so a press that ends while the sheet closes can still send.
  late final ProviderContainer _container = ProviderScope.containerOf(context);

  double? _wanted;
  int _inFlight = 0;

  Future<void> _send(double speed) async {
    setState(() => _wanted = speed);
    _inFlight++;
    try {
      await _container.read(playerControllerProvider).setSpeed(speed);
    } on Object catch (e, st) {
      _log.warning('speed command failed: ${e.runtimeType}', null, st);
    } finally {
      _inFlight--;
      _dropWantedWhenIdle();
    }
  }

  /// The setting is written inside the command, so it has arrived by the time
  /// the command is done; one more frame lets the page see it before the
  /// wanted value goes (no flash of the old number).
  void _dropWantedWhenIdle() {
    if (!mounted || _inFlight > 0 || _wanted == null) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _inFlight == 0 && _wanted != null) {
          setState(() => _wanted = null);
        }
      })
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    return SoundSpeedSection(
      value: _wanted ?? ref.watch(speedProvider),
      onChanged: (v) => unawaited(_send(v)),
      lockedReason: widget.lockedReason,
    );
  }
}
