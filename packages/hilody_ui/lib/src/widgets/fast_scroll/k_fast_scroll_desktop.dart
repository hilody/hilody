import 'package:material_ui/material_ui.dart';

import 'k_fast_scroll_bar.dart';
import 'k_fast_scroll_bar_bubble.dart';
import 'k_fast_scroll_guard.dart';
import 'k_fast_scroll_keys.dart';
import 'k_fast_scroll_nav.dart';
import 'k_fast_scroll_row_focus.dart';
import 'k_fast_scroll_slider.dart';
import 'k_fast_scroll_tip.dart';

/// The desktop shell of a [KFastScroller]: the slim bar with its bubble, the
/// keys (type-ahead, Home / End), the hint, and the focus that follows a jump.
class KFastScrollDesktop extends StatefulWidget {
  const KFastScrollDesktop({
    super.key,
    required this.nav,
    required this.tick,
    required this.child,
  });

  final KFastScrollNav nav;

  /// Fires on every scroll update and metrics change.
  final Listenable tick;
  final Widget child;

  @override
  State<KFastScrollDesktop> createState() => _KFastScrollDesktopState();
}

class _KFastScrollDesktopState extends State<KFastScrollDesktop> {
  // Holds focus when the target row is not built; not a Tab stop.
  final _node = FocusNode(debugLabel: 'KFastScroller', skipTraversal: true);
  final _rows = KFastScrollRows();
  final _dragging = ValueNotifier(false);
  final _tip = ValueNotifier<({String text, String prefix})?>(null);
  final _ring = ValueNotifier<int?>(null);
  late final KFastScrollKeys _keys;

  bool _pageOn = true;
  FocusScopeNode? _scope;

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocus);
    _keys = KFastScrollKeys(
      canAct: _canAct,
      homeEndOk: () => kFastScrollHomeEndOk(_node),
      ignored: () => widget.nav.config.typeAheadIgnored,
      search: () => widget.nav.config.onTypeAhead,
      onFound: _found,
      onTip: _showTip,
      onTyping: _takeFocus,
      onHome: () => _toEnd(top: true),
      onEnd: () => _toEnd(top: false),
    );
  }

  /// The ring stands for list focus only: a dialog that takes it away must not
  /// get a stale ring back when it closes.
  void _onFocus() {
    if (!_node.hasPrimaryFocus) _ring.value = null;
  }

  @override
  void dispose() {
    _node.removeListener(_onFocus);
    _keys.dispose();
    _rows.dispose();
    _node.dispose();
    _dragging.dispose();
    _tip.dispose();
    _ring.dispose();
    super.dispose();
  }

  /// The page is on top and showing, and focus is where typing means the list.
  bool _canAct() =>
      mounted &&
      _pageOn &&
      kFastScrollOnScreen(context) &&
      kFastScrollFocusAllows(_scope);

  void _toEnd({required bool top}) {
    final p = widget.nav.position;
    if (p == null || !p.hasContentDimensions) return;
    widget.nav.config.controller.jumpTo(top ? 0 : p.maxScrollExtent);
  }

  void _found(int index) {
    if (!widget.nav.jumpToIndex(index)) return;
    _node.requestFocus();
    _ring.value = index;
    _rows.reach(index, (rowFocused) {
      if (mounted) _ring.value = rowFocused ? null : index;
    });
  }

  /// Typing means the list: with focus elsewhere (or nowhere) take it, so a
  /// Space typed next reaches this node's key handler and not a global one. A
  /// row of this list that has focus keeps it.
  void _takeFocus() {
    if (!_node.hasFocus) _node.requestFocus();
  }

  void _showTip(String? prefix, bool found) {
    final tip = widget.nav.config.typeAheadTip;
    _tip.value = prefix == null || tip == null
        ? null
        : (text: tip(prefix, found), prefix: prefix);
  }

  ({double pixels, double max, double viewport})? _metrics() {
    final p = widget.nav.position;
    if (p == null || !p.hasContentDimensions) return null;
    return (
      pixels: p.pixels,
      max: p.maxScrollExtent,
      viewport: p.viewportDimension,
    );
  }

  @override
  Widget build(BuildContext context) {
    _pageOn =
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        TickerMode.valuesOf(context).enabled;
    _scope = FocusScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final config = widget.nav.config;
    final media = MediaQuery.paddingOf(context);
    final padding = EdgeInsets.only(top: media.top, bottom: media.bottom);
    // Page keys need this list's controller while focus is on the list node.
    return PrimaryScrollController(
      controller: config.controller,
      automaticallyInheritForPlatforms: const {},
      child: KFastScrollRowsScope(
        rows: _rows,
        child: Focus(
          focusNode: _node,
          skipTraversal: true,
          // Focused rows are descendants: a Space the type-ahead took ends
          // here, before the app's Space shortcut activates the row.
          onKeyEvent: (_, event) => _keys.consumes(event)
              ? KeyEventResult.handled
              : KeyEventResult.ignored,
          child: Stack(
            fit: StackFit.expand,
            children: [
              KFastScrollBar(
                controller: config.controller,
                onDrag: (held) => _dragging.value = held,
                padding: padding,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                hoverColor: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                heldColor: scheme.primary,
                child: widget.child,
              ),
              Positioned.fill(
                child: ListenableBuilder(
                  listenable: Listenable.merge([_ring, _node]),
                  builder: (context, _) {
                    final index = _ring.value;
                    if (index == null || !_node.hasPrimaryFocus) {
                      return const SizedBox.shrink();
                    }
                    return KFastScrollRing(
                      rect: () => widget.nav.rowRect(index),
                      repaint: widget.tick,
                    );
                  },
                ),
              ),
              Positioned.fill(
                child: KFastScrollBarBubble(
                  repaint: widget.tick,
                  dragging: _dragging,
                  metrics: _metrics,
                  label: () => widget.nav.labelAt(0),
                  padding: padding,
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: KFastScrollBar.hoverThickness,
                child: KFastScrollTrackSlider(
                  repaint: widget.tick,
                  scrollable: () => (_metrics()?.max ?? 0) > 0,
                  label: config.semanticLabel,
                  labelAt: widget.nav.labelAt,
                  onStep: widget.nav.step,
                ),
              ),
              Positioned.fill(
                child: ValueListenableBuilder(
                  valueListenable: _tip,
                  builder: (context, text, _) => KFastScrollTip(
                    text: text?.text,
                    prefix: text?.prefix ?? '',
                    inset: config.typeAheadTipInset,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
