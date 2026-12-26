import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The caret of the sung line on one of its sweeps: the words, or with [end]
/// set the side of it that [closing] names. Only the sweep of the words tells
/// where it [moved]: the list and the card follow those.
KSweepCaret codeCaret(
  CodeBlink blink,
  Color color, {
  required ValueListenable<Duration>? clock,
  required Duration? end,
  required bool closing,
  required void Function(RenderBox sweep, Rect cell) moved,
}) => KSweepCaret(
  on: end == null ? blink : _CaretSide(blink, clock, end, closing: closing),
  paint: (canvas, cell, direction) => canvas.drawRect(
    Rect.fromLTWH(
      direction == TextDirection.rtl ? cell.left - 4 : cell.left + 1,
      cell.top + cell.height * .08,
      3,
      cell.height * .84,
    ),
    Paint()..color = color,
  ),
  moved: (sweep, cell) {
    if (!closing) moved(sweep, cell);
  },
);

/// The blink of the caret on one side of [end]: on the row that closes the
/// statement when [closing], else on the words. Both repaint as the time
/// passes it, and read it then.
class _CaretSide implements ValueListenable<bool> {
  const _CaretSide(this.blink, this.clock, this.end, {required this.closing});

  final ValueListenable<bool> blink;
  final ValueListenable<Duration>? clock;
  final Duration end;
  final bool closing;

  @override
  bool get value {
    final at = clock?.value;
    return blink.value && (at == null || at >= end) == closing;
  }

  @override
  void addListener(VoidCallback listener) => blink.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => blink.removeListener(listener);
}

/// Turns the caret while it stands: not while it moves along.
class CodeBlink extends ValueNotifier<bool> {
  CodeBlink() : super(true) {
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _run());
  }

  /// How long the caret holds after a move, then each half of its blink.
  static const _rest = Duration(milliseconds: 400);
  static const _half = Duration(milliseconds: 530);

  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  bool _allowed = false;
  bool _disposed = false;

  set allowed(bool allowed) {
    if (allowed == _allowed) return;
    _allowed = allowed;
    // Called from build: the value only changes off it.
    if (allowed) {
      _run();
    } else {
      _timer?.cancel();
      _timer = null;
      // Stopped in the dark half, it has to show again.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && !_allowed) value = true;
      });
    }
  }

  void moved() {
    value = true;
    _timer?.cancel();
    _timer = null;
    _run();
  }

  void _run() {
    if (!_allowed || !SchedulerBinding.instance.framesEnabled) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer(_rest, () {
      value = false;
      _timer = Timer.periodic(_half, (_) => value = !value);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}
