import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';

/// Tint of the folder a move up just left: full strength for a moment, then
/// fading; with reduced motion it holds the same time and goes off. Also
/// scrolls that row into view ([index] of [count] entries).
class KFolderPickerReveal {
  KFolderPickerReveal({required TickerProvider vsync})
    : _controller = AnimationController(vsync: vsync);

  final AnimationController _controller;
  CurvedAnimation? _curve;

  /// The tinted entry, null when none.
  String? id;

  /// Outdates the retries queued by an earlier [start].
  int _run = 0;

  final GlobalKey _rowKey = GlobalKey(debugLabel: 'KFolderPickerReveal');

  /// The key the row of [entryId] must carry: set only for the tinted entry,
  /// compared by equality (ids from a source may be equal copies).
  Key? keyFor(String entryId) => entryId == id ? _rowKey : null;

  /// Tint strength of [id], 1 = full.
  Animation<double> get strength => ReverseAnimation(_curve ?? _controller);

  void start({
    required String id,
    required int index,
    required int count,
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
    _bringIntoView(
      run: ++_run,
      count: count,
      index: index,
      scroll: scroll,
      mounted: mounted,
    );
  }

  /// Rows are built lazily: while the row is not built, jump to where the
  /// average row height puts it (the list's own estimate), then bring it fully
  /// in once it is there.
  void _bringIntoView({
    required int run,
    required int count,
    required int index,
    required ScrollController scroll,
    required bool Function() mounted,
    int attempt = 0,
  }) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted() || run != _run) return;
      final row = _rowKey.currentContext;
      if (row != null) {
        Scrollable.ensureVisible(row);
        return;
      }
      if (attempt >= 4 || count == 0 || !scroll.hasClients) return;
      final p = scroll.position;
      final perRow = (p.maxScrollExtent + p.viewportDimension) / count;
      scroll.jumpTo((index * perRow).clamp(0, p.maxScrollExtent));
      _bringIntoView(
        run: run,
        count: count,
        index: index,
        scroll: scroll,
        mounted: mounted,
        attempt: attempt + 1,
      );
    });
  }

  /// Another row was tapped: the tint goes off at once.
  void stop() {
    _run++;
    id = null;
    _controller.stop();
  }

  void dispose() {
    _curve?.dispose();
    _controller.dispose();
  }
}
