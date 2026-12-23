import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// How often the wall-clock texts ("đến 23:40") look at the clock again.
const sleepTimerClockRefresh = Duration(seconds: 15);

/// The wall clock of the custom screen; a test overrides it.
final sleepTimerWallClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

/// Builds with the current wall-clock time and again every
/// [sleepTimerClockRefresh], so a modal left open does not show a stale
/// "đến …". The timer stops with the widget. [clock] is for tests.
class SleepTimerClockBuilder extends StatefulWidget {
  const SleepTimerClockBuilder({super.key, required this.builder, this.clock});

  final Widget Function(BuildContext context, DateTime now) builder;
  final DateTime Function()? clock;

  @override
  State<SleepTimerClockBuilder> createState() => _SleepTimerClockBuilderState();
}

class _SleepTimerClockBuilderState extends State<SleepTimerClockBuilder> {
  Timer? _timer;

  /// The time shown while a finger moves the ruler: a new minute would rebuild
  /// it and drop the drag.
  DateTime? _held;

  /// What is dragged: replaced meanwhile (another kind), it never tells its end.
  BuildContext? _dragged;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(sleepTimerClockRefresh, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n is ScrollStartNotification && n.dragDetails != null) {
            _held = _now();
            _dragged = n.context;
          } else if (n is ScrollEndNotification && _held != null) {
            setState(() => _held = null);
          }
          return false;
        },
        child: widget.builder(
          context,
          (_dragged?.mounted ?? false ? _held : null) ?? _now(),
        ),
      );
}
