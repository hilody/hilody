import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

/// Builds with whether [clock] has passed [end], again only when that turns;
/// without a clock it has.
class WhenPassed extends StatefulWidget {
  const WhenPassed({
    super.key,
    required this.clock,
    required this.end,
    required this.builder,
  });

  final ValueListenable<Duration>? clock;
  final Duration end;
  final Widget Function(bool passed) builder;

  @override
  State<WhenPassed> createState() => _WhenPassedState();
}

class _WhenPassedState extends State<WhenPassed> {
  late bool _passed = _now;

  bool get _now => (widget.clock?.value ?? widget.end) >= widget.end;

  void _tick() {
    if (_now != _passed) setState(() => _passed = _now);
  }

  @override
  void initState() {
    super.initState();
    widget.clock?.addListener(_tick);
  }

  @override
  void didUpdateWidget(WhenPassed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock != widget.clock) {
      oldWidget.clock?.removeListener(_tick);
      widget.clock?.addListener(_tick);
    }
    _passed = _now;
  }

  @override
  void dispose() {
    widget.clock?.removeListener(_tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_passed);
}
