import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_motion.dart';
import 'k_fast_scroll_desktop.dart';
import 'k_fast_scroll_flash.dart';
import 'k_fast_scroll_nav.dart';
import 'k_fast_scroll_sections.dart';
import 'k_fast_scroll_sheet.dart';
import 'k_fast_scroll_target.dart';
import 'k_fast_scroll_thumb.dart';
import 'k_fast_scroller_config.dart';

/// Fast scrolling for a long list: wraps a [ScrollView], turns its default
/// scrollbars off and adds the shell's own: on mobile a draggable thumb with
/// a group bubble and a jump sheet, on desktop a slim bar with the bubble,
/// type-ahead and Home / End. Knows only strings and ints. The parameters are
/// described on [KFastScrollerConfig].
class KFastScroller extends StatefulWidget {
  const KFastScroller({
    super.key,
    required this.controller,
    required this.targets,
    required this.semanticLabel,
    required this.child,
    this.sections,
    this.jumpSheet,
    this.onTypeAhead,
    this.typeAheadTip,
    this.typeAheadIgnored = const {},
    this.typeAheadTipInset = 0,
    this.enabled = true,
    this.minScreens = 3,
    this.reveal,
  });

  final ScrollController controller;
  final List<KFastScrollTargetController> targets;
  final String semanticLabel;
  final KFastScrollSections? sections;
  final KFastScrollSheetTexts? jumpSheet;
  final Future<int?> Function(String prefix)? onTypeAhead;
  final String Function(String prefix, bool found)? typeAheadTip;
  final Set<String> typeAheadIgnored;
  final double typeAheadTipInset;
  final bool enabled;
  final int minScreens;

  /// A row to bring into view and tint once (a folder just left); see
  /// [KFastScrollReveal]. Works on both shells and when [enabled] is false.
  final KFastScrollReveal? reveal;

  /// The scroll view; it must use [controller].
  final Widget child;

  @override
  State<KFastScroller> createState() => KFastScrollerState();
}

/// State of a [KFastScroller]; public only so tests can read [debugFlashIndex].
class KFastScrollerState extends State<KFastScroller> {
  final _shown = ValueNotifier(false);
  final _tick = ValueNotifier(0);
  late final _nav = KFastScrollNav(
    () => KFastScrollerConfig(
      controller: widget.controller,
      targets: widget.targets,
      semanticLabel: widget.semanticLabel,
      sections: widget.sections,
      jumpSheet: widget.jumpSheet,
      onTypeAhead: widget.onTypeAhead,
      typeAheadTip: widget.typeAheadTip,
      typeAheadIgnored: widget.typeAheadIgnored,
      typeAheadTipInset: widget.typeAheadTipInset,
      enabled: widget.enabled,
      minScreens: widget.minScreens,
    ),
  );
  // Keeps the scroll view (and its position) alive when `enabled` flips or the
  // shell changes: the same element is moved, not rebuilt.
  final _childKey = GlobalKey(debugLabel: 'KFastScroller child');
  Timer? _hide;
  bool _holding = false;
  bool _desktop = false;
  ({int index, int nonce, bool reveal})? _flash;
  int _flashNonce = 0;

  // Reveal: waits for the row to have a place, gives up after a short while.
  bool _revealing = false;
  int _revealIndex = 0;
  Timer? _revealGiveUp;
  // Last id that started a reveal; kept while the reveal is null (a filter
  // hid the row), so the same id never reveals twice.
  Object? _revealedId;

  /// Global index of the row being tinted now; null when none.
  @visibleForTesting
  int? get debugFlashIndex => _flash?.index;

  @override
  void initState() {
    super.initState();
    _tick.addListener(_dropGoneFlash);
    final r = widget.reveal;
    if (r != null) _startReveal(r);
  }

  /// The list narrowed under the reveal tint: its row is gone, so is the tint.
  void _dropGoneFlash() {
    final f = _flash;
    if (mounted &&
        f != null &&
        f.reveal &&
        f.index >= widget.targets.itemTotal) {
      setState(() => _flash = null);
    }
  }

  @override
  void didUpdateWidget(KFastScroller oldWidget) {
    super.didUpdateWidget(oldWidget);
    final r = widget.reveal;
    if (r == null) {
      _stopReveal();
    } else if (r.id != _revealedId) {
      _startReveal(r);
    }
  }

  @override
  void dispose() {
    _stopReveal();
    _tick.removeListener(_dropGoneFlash);
    _hide?.cancel();
    _shown.dispose();
    _tick.dispose();
    super.dispose();
  }

  bool _onNotification(Notification n) {
    final (depth, axis) = switch (n) {
      ScrollMetricsNotification(:final depth, :final metrics) => (
        depth,
        metrics.axis,
      ),
      ScrollNotification(:final depth, :final metrics) => (depth, metrics.axis),
      _ => (-1, null),
    };
    if (depth != 0 || axis != Axis.vertical) return false;
    _bump();
    if (n is ScrollUpdateNotification && !_desktop && widget.enabled) {
      _reveal();
    }
    return false;
  }

  void _startReveal(KFastScrollReveal r) {
    _stopReveal();
    _revealedId = r.id;
    _revealing = true;
    _revealIndex = r.index;
    _tick.addListener(_tryReveal);
    _revealGiveUp = Timer(KMotion.focusSettle, _stopReveal);
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryReveal());
  }

  void _stopReveal() {
    _revealing = false;
    _revealGiveUp?.cancel();
    _revealGiveUp = null;
    _tick.removeListener(_tryReveal);
  }

  /// Once the row has a place: scrolls to it unless it is fully in view under
  /// the pinned part, then tints it. Runs again on every scroll metrics change
  /// until it succeeds or the wait is over.
  void _tryReveal() {
    if (!mounted || !_revealing) return;
    // An index the list does not have (yet) is not a row: wait, never fall
    // back to the last row.
    if (_revealIndex < 0 || _revealIndex >= widget.targets.itemTotal) return;
    final p = _nav.position;
    final rect = _nav.rowRect(_revealIndex);
    if (p == null || !p.hasContentDimensions || rect == null) return;
    _stopReveal();
    final pinned = widget.targets.pinnedExtentOf(_revealIndex) ?? 0;
    final inView =
        rect.top >= pinned - 0.5 &&
        rect.top + rect.height <= p.viewportDimension + 0.5;
    if (!inView) _nav.jumpToIndex(_revealIndex);
    setState(
      () => _flash = (index: _revealIndex, nonce: ++_flashNonce, reveal: true),
    );
  }

  /// Tells the listeners the scroll state changed. A list that shrinks under
  /// the thumb notifies during layout, where a rebuild may not be scheduled.
  void _bump() {
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _tick.value++;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tick.value++;
    });
  }

  /// Shows the thumb; it hides after the quiet time unless a finger is on it.
  void _reveal() {
    _shown.value = true;
    _hide?.cancel();
    if (_holding) return;
    _hide = Timer(KMotion.fastScrollHideDelay, () => _shown.value = false);
  }

  void _hold(bool held) {
    _holding = held;
    _reveal();
  }

  Future<void> _openSheet() async {
    final s = widget.sections;
    final texts = widget.jumpSheet;
    final top = _nav.topIndex();
    if (s == null || s.isEmpty || texts == null || top == null) return;
    final picked = await showKFastScrollSheet(
      context,
      sections: s,
      currentIndex: s.sectionIndexAt(top),
      texts: texts,
    );
    if (!mounted || picked == null) return;
    // The row of the group as it was when the sheet showed it; groups may
    // have changed while it was open.
    final first = s.sections[picked].firstIndex;
    if (!_nav.jumpToIndex(first)) return;
    setState(
      () => _flash = (index: first, nonce: ++_flashNonce, reveal: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scrolling = KeyedSubtree(
      key: _childKey,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: widget.child,
      ),
    );
    _desktop = FormFactor.of(context) == FormFactor.desktop;
    var maybeFlash = _flash;
    // The list narrowed under the tint: the row is gone, so is the tint.
    if (maybeFlash != null &&
        maybeFlash.reveal &&
        maybeFlash.index >= widget.targets.itemTotal) {
      maybeFlash = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (_flash?.reveal ?? false)) setState(() => _flash = null);
      });
    }
    final flash = maybeFlash;
    final Widget list;
    if (!widget.enabled) {
      list = scrolling;
    } else if (_desktop) {
      list = KFastScrollDesktop(nav: _nav, tick: _tick, child: scrolling);
    } else {
      list = Stack(
        fit: StackFit.expand,
        children: [
          scrolling,
          Positioned.fill(
            child: KFastScrollThumb(
              controller: widget.controller,
              repaint: _tick,
              shown: _shown,
              minScreens: widget.minScreens,
              semanticLabel: widget.semanticLabel,
              labelAt: _nav.labelAt,
              onHold: _hold,
              onTap: _openSheet,
              onReveal: _reveal,
              onStep: _nav.step,
            ),
          ),
        ],
      );
    }
    final instant = MediaQuery.disableAnimationsOf(context);
    return NotificationListener<Notification>(
      onNotification: _onNotification,
      // A touch anywhere in the list (another row, a button) ends the reveal
      // tint at once; scrolling alone does not.
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (_flash?.reveal ?? false) setState(() => _flash = null);
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Under the list, so the row keeps its cover and text colours.
            // Always the first child, so the list is never re-parented.
            if (flash == null)
              const SizedBox.shrink()
            else
              Positioned.fill(
                child: KFastScrollFlash(
                  key: ValueKey(flash.nonce),
                  rect: () => _nav.rowRect(flash.index),
                  repaint: _tick,
                  rounded: _desktop,
                  curve: flash.reveal
                      ? KMotion.revealFlashCurve
                      : KMotion.jumpFlashCurve,
                  duration: !flash.reveal
                      ? KMotion.jumpFlash
                      : instant
                      ? KMotion.revealHold
                      : KMotion.revealFlash,
                  color: flash.reveal
                      ? Theme.of(context).colorScheme.secondaryContainer
                      : null,
                  onDone: () {
                    if (mounted && _flash?.nonce == flash.nonce) {
                      setState(() => _flash = null);
                    }
                  },
                ),
              ),
            list,
          ],
        ),
      ),
    );
  }
}
