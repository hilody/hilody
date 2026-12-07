import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import 'k_icon_button.dart';
import 'selection_row.dart' show SelectionRowAction;

/// Marks the keyboard-focusable surface of a [SelectionRow] (its `InkWell`),
/// so a sheet can move focus from row to row. Internal: not exported.
class SelectionRowMarker extends InheritedWidget {
  const SelectionRowMarker({
    super.key,
    required this.selected,
    required super.child,
  });

  /// Whether the row is the chosen one (the arrow keys enter a list there).
  final bool selected;

  /// The marker above [context], or null outside a row.
  static SelectionRowMarker? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SelectionRowMarker>();

  @override
  bool updateShouldNotify(SelectionRowMarker old) => selected != old.selected;
}

/// Wraps the actions of a row: focus inside it belongs to an action button,
/// not to the row itself. Internal: not exported.
class SelectionRowActionZone extends InheritedWidget {
  const SelectionRowActionZone({super.key, required super.child});

  static bool isIn(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SelectionRowActionZone>() != null;

  @override
  bool updateShouldNotify(SelectionRowActionZone old) => false;
}

/// Tells its [builder] whether a quiet action is revealed: the pointer is over
/// the row, focus is inside it, or the row is [selected]. Only built when a row
/// has a quiet action on the desktop shell.
class SelectionRowReveal extends StatefulWidget {
  const SelectionRowReveal({
    super.key,
    required this.selected,
    required this.builder,
  });

  final bool selected;
  final Widget Function(BuildContext context, bool revealed) builder;

  @override
  State<SelectionRowReveal> createState() => _SelectionRowRevealState();
}

class _SelectionRowRevealState extends State<SelectionRowReveal> {
  bool _hover = false;
  bool _focus = false;

  void _setHover(bool v) {
    if (_hover != v) setState(() => _hover = v);
  }

  void _setFocus(bool v) {
    if (_focus != v) setState(() => _focus = v);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: _setFocus,
        child: widget.builder(context, _hover || _focus || widget.selected),
      ),
    );
  }
}

/// Opacity of a toggled action while it is off.
const double _toggledOffOpacity = 0.5;

/// The action buttons of a row, in order. A quiet action keeps its slot while
/// hidden and is skipped by focus traversal until [revealed].
List<Widget> selectionRowActionButtons(
  List<SelectionRowAction> actions, {
  required bool dense,
  required bool revealed,
  bool rowEnabled = true,
}) {
  return [
    for (final a in actions)
      () {
        if (a.label case final label?) {
          // Flexible: under a width cap the label wraps instead of overflowing.
          return Flexible(
            child: TextButton(
              onPressed: rowEnabled ? a.onPressed : null,
              child: Text(label),
            ),
          );
        }
        Widget button = KIconButton(
          icon: a.icon!,
          tooltip: a.tooltip!,
          size: dense ? KIconSize.sm : KIconSize.md,
          selected: a.toggled,
          selectedIcon: a.selectedIcon,
          onPressed: a.onPressed,
        );
        if (a.toggled == false) {
          button = Opacity(opacity: _toggledOffOpacity, child: button);
        }
        if (a.quiet) {
          button = ExcludeFocus(
            excluding: !revealed,
            child: Visibility(
              visible: revealed,
              maintainSize: true,
              maintainState: true,
              maintainAnimation: true,
              child: button,
            ),
          );
        }
        return button;
      }(),
  ];
}
