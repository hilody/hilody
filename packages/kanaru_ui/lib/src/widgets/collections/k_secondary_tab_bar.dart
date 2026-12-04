import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import 'k_secondary_tab.dart';
import 'k_secondary_tab_bar_edges.dart';
import 'k_secondary_tab_bar_reveal.dart';
import 'k_secondary_tab_underline.dart';

/// Page-level secondary tab bar (tabs of the online source page): one scrolling
/// row, left aligned, on `surface` with a 1 px `outlineVariant` divider below.
/// One shared 3 dp `primary` underline slides and resizes between the tabs and
/// the labels blend towards `primary` with it. With [position] it follows that
/// fractional index (a page being dragged); without, it animates to
/// [selectedIndex] with `KMotion` (instantly when animations are off). The
/// bar scrolls it fully into view on build and after each selection.
///
/// Keyboard: only the selected tab is in the Tab order; ← / → / Home / End
/// call [onSelected] and move focus; Enter / Space select the focused tab.
/// Text comes from the caller (kanaru_ui has no l10n).
class KSecondaryTabBar extends StatefulWidget {
  const KSecondaryTabBar({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    required this.backTooltip,
    required this.backLabel,
    required this.forwardTooltip,
    required this.forwardLabel,
    this.leading,
    this.position,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Desktop scroll buttons (tooltip and screen-reader label of each).
  final String backTooltip;
  final String backLabel;
  final String forwardTooltip;
  final String forwardLabel;

  /// Fixed widget before the tabs, followed by a thin divider.
  final Widget? leading;

  /// Fractional index of the tab shown (1.5 = halfway between tabs 1 and 2),
  /// driven by the caller, e.g. a `PageController` while dragging. Only the
  /// underline and label colours repaint on a change. Null: the bar animates
  /// to [selectedIndex] itself.
  final ValueListenable<double>? position;

  @override
  State<KSecondaryTabBar> createState() => _KSecondaryTabBarState();
}

class _KSecondaryTabBarState extends State<KSecondaryTabBar>
    with SingleTickerProviderStateMixin {
  static const double _height = 48;
  final _scroll = ScrollController();
  final _paintKey = GlobalKey();
  late final AnimationController _anim = AnimationController(vsync: this);
  late final ValueNotifier<double> _own = ValueNotifier(_clampIndex());
  double _from = 0;
  double _to = 0;
  late List<GlobalKey> _keys = _newKeys();
  late List<FocusNode> _nodes = _newNodes();

  late List<GlobalKey> _marks = _newKeys();

  double _clampIndex() => widget.selectedIndex
      .clamp(0, widget.labels.isEmpty ? 0 : widget.labels.length - 1)
      .toDouble();

  ValueListenable<double> get _position => widget.position ?? _own;

  void _onAnim() {
    final t = KMotion.slide.transform(_anim.value);
    _own.value = _from + (_to - _from) * t;
  }

  /// Moves the own position to the selected tab (no external position).
  void _followSelection() {
    _anim.stop();
    _from = _own.value;
    _to = _clampIndex();
    if (_from == _to) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _own.value = _to;
      return;
    }
    _anim.duration = KMotion.normal;
    _anim.forward(from: 0);
  }

  List<GlobalKey> _newKeys() =>
      List.generate(widget.labels.length, (_) => GlobalKey());
  List<FocusNode> _newNodes() => List.generate(
    widget.labels.length,
    (i) => FocusNode(debugLabel: 'secondary tab $i'),
  );

  @override
  void initState() {
    super.initState();
    _anim.addListener(_onAnim);
    _revealAfterFrame(animate: false);
  }

  @override
  void didUpdateWidget(KSecondaryTabBar old) {
    super.didUpdateWidget(old);
    final count = old.labels.length != widget.labels.length;
    if (count) {
      final hadFocus = _nodes.any((n) => n.hasFocus);
      for (final n in _nodes) {
        n.dispose();
      }
      _keys = _newKeys();
      _marks = _newKeys();
      _nodes = _newNodes();
      if (hadFocus) {
        // The focused node was replaced: keep focus on the selected tab.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final i = widget.selectedIndex;
          if (mounted && i >= 0 && i < _nodes.length) _nodes[i].requestFocus();
        });
      }
    }
    if (old.position != widget.position) {
      _anim.stop();
      _own.value = _clampIndex();
    }
    if (count || old.selectedIndex != widget.selectedIndex) {
      _revealAfterFrame(animate: true);
      if (widget.position == null) _followSelection();
    }
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _scroll.dispose();
    _anim.dispose();
    _own.dispose();
    super.dispose();
  }

  void _revealAfterFrame({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final i = widget.selectedIndex;
      revealSecondaryTab(
        scroll: _scroll,
        tabKey: i >= 0 && i < _keys.length ? _keys[i] : null,
        inset: FormFactor.of(context) == FormFactor.desktop
            ? kSecondaryTabArrowWidth
            : 0,
        animate: animate && !MediaQuery.disableAnimationsOf(context),
      );
    });
  }

  KeyEventResult _onKey(int i, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final last = widget.labels.length - 1;
    final int? target = switch (key) {
      LogicalKeyboardKey.arrowLeft => i > 0 ? i - 1 : i,
      LogicalKeyboardKey.arrowRight => i < last ? i + 1 : i,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => last,
      LogicalKeyboardKey.enter ||
      LogicalKeyboardKey.numpadEnter ||
      LogicalKeyboardKey.space => i,
      _ => null,
    };
    if (target == null) return KeyEventResult.ignored;
    widget.onSelected(target);
    _nodes[target].requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tabs = SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      child: Stack(
        children: [
          Row(
            children: [
              for (var i = 0; i < widget.labels.length; i++)
                KSecondaryTab(
                  key: _keys[i],
                  label: widget.labels[i],
                  index: i,
                  position: _position,
                  markKey: _marks[i],
                  selected: i == widget.selectedIndex,
                  focusNode: _nodes[i],
                  height: _height,
                  onTap: () => widget.onSelected(i),
                  onKey: (event) => _onKey(i, event),
                ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: kSecondaryUnderline,
            child: IgnorePointer(
              child: KSecondaryTabUnderline(
                position: _position,
                markKeys: _marks,
                paintKey: _paintKey,
              ),
            ),
          ),
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SizedBox(
        height: _height + 1,
        child: Row(
          children: [
            if (widget.leading != null) ...[
              widget.leading!,
              VerticalDivider(
                width: 1,
                thickness: 1,
                indent: KSpace.x2,
                endIndent: KSpace.x2,
                color: scheme.outlineVariant,
              ),
            ],
            Expanded(
              child: KSecondaryTabBarEdges(
                controller: _scroll,
                backTooltip: widget.backTooltip,
                backLabel: widget.backLabel,
                forwardTooltip: widget.forwardTooltip,
                forwardLabel: widget.forwardLabel,
                child: tabs,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
