import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/first_run_gate.dart';

/// How long taps stay unheard after the first page of the app appears: the
/// time to see that the page has changed and to stop aiming at the arrow. A
/// tap half a second after the frame still came from a finger on its way to
/// the arrow (seen on a phone), so it is longer than a double tap.
const Duration setupHandoffQuietTime = Duration(milliseconds: 800);

/// Keeps a tap meant for the setup page's arrow from landing on the page that
/// replaces it.
///
/// The arrow and the app's bottom bar sit at the same place, and the first
/// frame of the app can take a while to draw; a second tap on the arrow (or
/// one the system held back while that frame was drawn) would hit whatever
/// the new page has there. The guard is armed only by the change from setup
/// to the app, from that build until [setupHandoffQuietTime] after the first
/// frame that shows the new page; at any other time it is not there.
class SetupHandoffGuard extends ConsumerStatefulWidget {
  const SetupHandoffGuard({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SetupHandoffGuard> createState() => _SetupHandoffGuardState();
}

class _SetupHandoffGuardState extends ConsumerState<SetupHandoffGuard> {
  bool _quiet = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    ref.listenManual(firstRunRequiredProvider, (previous, required) {
      if (previous == true && !required) _arm();
    });
  }

  void _arm() {
    _timer?.cancel();
    setState(() => _quiet = true);
    // After the frame that builds the new page, so the quiet time starts when
    // it is on screen and not while it is still being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _timer?.cancel();
      _timer = Timer(setupHandoffQuietTime, () {
        if (mounted) setState(() => _quiet = false);
      });
    });
    // A frame may not follow on its own.
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(ignoring: _quiet, child: widget.child);
}
