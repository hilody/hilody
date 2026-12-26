import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../state/lyrics_code_art_provider.dart' show codeArtBox;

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
  CodeCaretShape shape = CodeCaretShape.bar,
  double fontSize = 0,
  ui.Image? image,
}) => KSweepCaret(
  on: end == null ? blink : _CaretSide(blink, clock, end, closing: closing),
  paint: (canvas, cell, direction) {
    // [top] and [height] as shares of the row; before the character in right
    // to left text.
    void draw(double width, double top, double height) => canvas.drawRect(
      Rect.fromLTWH(
        direction == TextDirection.rtl ? cell.left - width - 1 : cell.left + 1,
        cell.top + cell.height * top,
        width,
        cell.height * height,
      ),
      Paint()..color = color,
    );
    if (image != null) {
      // At the foot of the row.
      paintImage(
        canvas: canvas,
        rect: Rect.fromLTWH(
          direction == TextDirection.rtl
              ? cell.left - codeArtBox - 1
              : cell.left + 1,
          cell.bottom - codeArtBox - cell.height * .1,
          codeArtBox,
          codeArtBox,
        ),
        image: image,
        fit: BoxFit.contain,
        alignment: Alignment.bottomCenter,
        filterQuality: FilterQuality.none,
      );
      return;
    }
    switch (shape) {
      case CodeCaretShape.bar:
        draw(3, .08, .84);
      case CodeCaretShape.block:
        draw(fontSize * .42, .14, .76);
      case CodeCaretShape.underline:
        draw(fontSize * .55, .92 - 3 / cell.height, 3 / cell.height);
    }
  },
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
