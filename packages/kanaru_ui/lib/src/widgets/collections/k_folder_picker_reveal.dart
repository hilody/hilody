import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';

/// Tint of the folder a move up just left: full strength for a moment, then
/// fading; with reduced motion it holds the same time and goes off. Also
/// scrolls that row into view.
class KFolderPickerReveal {
  KFolderPickerReveal({required TickerProvider vsync})
    : _controller = AnimationController(vsync: vsync);

  final AnimationController _controller;
  CurvedAnimation? _curve;

  /// The tinted entry, null when none.
  String? id;

  /// Tint strength of [id], 1 = full.
  Animation<double> get strength => ReverseAnimation(_curve ?? _controller);

  void start({
    required String id,
    required int index,
    required bool reduceMotion,
    required ScrollController scroll,
    required bool Function() mounted,
  }) {
    _curve?.dispose();
    _controller.duration = reduceMotion
        ? KMotion.revealHold
        : KMotion.revealFlash;
    _curve = CurvedAnimation(
      parent: _controller,
      curve: reduceMotion ? const Threshold(1) : KMotion.revealFlashCurve,
    );
    this.id = id;
    _controller.forward(from: 0);
    // Rows are built lazily: jump near the row, then bring it fully in.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted()) return;
      if (scroll.hasClients && index > 5) {
        scroll.jumpTo((index * 56.0).clamp(0, scroll.position.maxScrollExtent));
      }
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final row = GlobalObjectKey(id).currentContext;
        if (mounted() && row != null) Scrollable.ensureVisible(row);
      });
    });
  }

  /// Another row was tapped: the tint goes off at once.
  void stop() {
    id = null;
    _controller.stop();
  }

  void dispose() {
    _curve?.dispose();
    _controller.dispose();
  }
}
