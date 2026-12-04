import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_space.dart';
import 'k_secondary_tab.dart';
import 'k_secondary_tab_bar_edges.dart';
import 'k_secondary_tab_bar_reveal.dart';

/// Page-level secondary tab bar (tabs of the online source page): one scrolling
/// row, left aligned, on `surface` with a 1 px `outlineVariant` divider below.
/// The selected tab is `primary` with a 3 dp underline under its label; the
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

  @override
  State<KSecondaryTabBar> createState() => _KSecondaryTabBarState();
}

class _KSecondaryTabBarState extends State<KSecondaryTabBar> {
  static const double _height = 48;
  final _scroll = ScrollController();
  late List<GlobalKey> _keys = _newKeys();
  late List<FocusNode> _nodes = _newNodes();

  List<GlobalKey> _newKeys() =>
      List.generate(widget.labels.length, (_) => GlobalKey());
  List<FocusNode> _newNodes() => List.generate(
    widget.labels.length,
    (i) => FocusNode(debugLabel: 'secondary tab $i'),
  );

  @override
  void initState() {
    super.initState();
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
      _nodes = _newNodes();
      if (hadFocus) {
        // The focused node was replaced: keep focus on the selected tab.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final i = widget.selectedIndex;
          if (mounted && i >= 0 && i < _nodes.length) _nodes[i].requestFocus();
        });
      }
    }
    if (count || old.selectedIndex != widget.selectedIndex) {
      _revealAfterFrame(animate: true);
    }
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _scroll.dispose();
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
      child: Row(
        children: [
          for (var i = 0; i < widget.labels.length; i++)
            KSecondaryTab(
              key: _keys[i],
              label: widget.labels[i],
              selected: i == widget.selectedIndex,
              focusNode: _nodes[i],
              height: _height,
              onTap: () => widget.onSelected(i),
              onKey: (event) => _onKey(i, event),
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
