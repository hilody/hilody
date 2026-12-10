import 'package:material_ui/material_ui.dart';

import 'k_fast_scroll_bar.dart';
import 'k_fast_scroll_keys.dart';
import 'k_fast_scroll_nav.dart';
import 'k_fast_scroll_row_focus.dart';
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
  // Holds focus on the list when the target row is not built; not a Tab stop.
  final _node = FocusNode(debugLabel: 'KFastScroller', skipTraversal: true);
  final _rows = KFastScrollRows();
  final _dragging = ValueNotifier(false);
  final _tip = ValueNotifier<String?>(null);
  final _ring = ValueNotifier<int?>(null);
  late final KFastScrollKeys _keys;

  bool _routeCurrent = true;
  bool _tickerOn = true;
  FocusScopeNode? _scope;

  @override
  void initState() {
    super.initState();
    _keys = KFastScrollKeys(
      canAct: _canAct,
      ignored: () => widget.nav.config.typeAheadIgnored,
      search: () => widget.nav.config.onTypeAhead,
      onFound: _found,
      onTip: _showTip,
      onHome: () => _toEnd(top: true),
      onEnd: () => _toEnd(top: false),
    );
  }

  @override
  void dispose() {
    _keys.dispose();
    _rows.dispose();
    _node.dispose();
    _dragging.dispose();
    _tip.dispose();
    _ring.dispose();
    super.dispose();
  }

  /// The page is on top and showing, and the focus is not in a text field or
  /// in a dialog / sheet (a scope that does not contain this page).
  bool _canAct() {
    if (!mounted || !_routeCurrent || !_tickerOn) return false;
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) return true;
    final ctx = focus.context;
    if (ctx != null &&
        (ctx.widget is EditableText ||
            ctx.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    final scope = focus.nearestScope;
    final mine = _scope;
    return mine == null ||
        scope == null ||
        scope == mine ||
        _inside(mine, scope);
  }

  bool _inside(FocusScopeNode mine, FocusScopeNode other) =>
      mine.ancestors.contains(other);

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

  void _showTip(String? prefix, bool found) {
    final tip = widget.nav.config.typeAheadTip;
    _tip.value = prefix == null || tip == null ? null : tip(prefix, found);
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
    _routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    _tickerOn = TickerMode.valuesOf(context).enabled;
    _scope = FocusScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final config = widget.nav.config;
    // Page keys act on the primary scroll controller when focus is on the list
    // node (outside the scroll view): give them this list's controller.
    return PrimaryScrollController(
      controller: config.controller,
      automaticallyInheritForPlatforms: const {},
      child: KFastScrollRowsScope(
        rows: _rows,
        child: Focus(
          focusNode: _node,
          skipTraversal: true,
          child: Stack(
            fit: StackFit.expand,
            children: [
              KFastScrollBar(
                controller: config.controller,
                onDrag: (held) => _dragging.value = held,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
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
                ),
              ),
              Positioned.fill(
                child: ValueListenableBuilder(
                  valueListenable: _tip,
                  builder: (context, text, _) => KFastScrollTip(
                    text: text,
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
