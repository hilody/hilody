import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// How fast the labels turn.
const double recordDegreesPerSecond = 26;

/// The longest step a frame turns by: time the frames were off (the app in the
/// background) does not move the labels.
const Duration _longestStep = Duration(milliseconds: 100);

/// The one ticker of the records below it, so that the labels of neighbours
/// share one angle. It runs only while [turning], [seen] and without reduced
/// motion, and [TickerMode] mutes it; the angle stays where it stopped.
class KRecordTurner extends StatefulWidget {
  const KRecordTurner({
    super.key,
    required this.turning,
    this.seen = true,
    required this.child,
  });

  /// The song plays. Records below are also drawn paler without it.
  final bool turning;

  /// False while nothing of the records shows: they stand still and keep
  /// their colour.
  final bool seen;
  final Widget child;

  static KRecordTurn of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KRecordTurn>()!;

  @override
  State<KRecordTurner> createState() => _KRecordTurnerState();
}

/// What [KRecordTurner] gives its records: [angle] in radians.
class KRecordTurn extends InheritedWidget {
  const KRecordTurn({
    super.key,
    required this.angle,
    required this.turning,
    required this.seen,
    required super.child,
  });

  final ValueListenable<double> angle;
  final bool turning;
  final bool seen;

  @override
  bool updateShouldNotify(KRecordTurn old) =>
      old.turning != turning || old.seen != seen;
}

class _KRecordTurnerState extends State<KRecordTurner>
    with SingleTickerProviderStateMixin {
  final _angle = ValueNotifier<double>(0);
  Ticker? _ticker;
  Duration _last = Duration.zero;

  void _tick(Duration elapsed) {
    var step = elapsed - _last;
    _last = elapsed;
    if (step > _longestStep) step = _longestStep;
    _angle.value =
        (_angle.value +
            step.inMicroseconds /
                Duration.microsecondsPerSecond *
                recordDegreesPerSecond *
                math.pi /
                180) %
        (2 * math.pi);
  }

  void _run() {
    final run =
        widget.turning &&
        widget.seen &&
        !MediaQuery.disableAnimationsOf(context);
    final ticker = _ticker ??= run ? createTicker(_tick) : null;
    if (ticker == null || run == ticker.isActive) return;
    if (run) {
      _last = Duration.zero;
      ticker.start();
    } else {
      ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(KRecordTurner old) {
    super.didUpdateWidget(old);
    _run();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KRecordTurn(
    angle: _angle,
    turning: widget.turning,
    seen: widget.seen,
    child: widget.child,
  );
}
