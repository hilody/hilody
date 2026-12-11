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

  /// The scroll view; it must use [controller].
  final Widget child;

  @override
  State<KFastScroller> createState() => _KFastScrollerState();
}

class _KFastScrollerState extends State<KFastScroller> {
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
  int? _flashIndex;
  int _flashNonce = 0;

  @override
  void dispose() {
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
    if (n is ScrollUpdateNotification && !_desktop) _reveal();
    return false;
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
    setState(() {
      _flashIndex = first;
      _flashNonce++;
    });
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
    if (!widget.enabled) return scrolling;
    _desktop = FormFactor.of(context) == FormFactor.desktop;
    return NotificationListener<Notification>(
      onNotification: _onNotification,
      child: _desktop
          ? KFastScrollDesktop(nav: _nav, tick: _tick, child: scrolling)
          : Stack(
              fit: StackFit.expand,
              children: [
                // Under the list, so the row keeps its cover and text colours.
                // Always one child here, so the list is never re-parented.
                if (_flashIndex != null)
                  Positioned.fill(
                    child: KFastScrollFlash(
                      key: ValueKey(_flashNonce),
                      rect: () => _flashIndex == null
                          ? null
                          : _nav.rowRect(_flashIndex!),
                      repaint: _tick,
                      rounded: false,
                      onDone: () {
                        if (mounted) setState(() => _flashIndex = null);
                      },
                    ),
                  )
                else
                  const SizedBox.shrink(),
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
            ),
    );
  }
}
