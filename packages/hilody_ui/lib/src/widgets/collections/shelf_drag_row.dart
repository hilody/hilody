import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../k_gap.dart';

/// Sideways item row of a shelf: scrolls by mouse drag too (Shift + wheel is
/// Flutter's default), shows a grab cursor (grabbing while a mouse button is
/// held), no scrollbar. Cards keep their own cursors. Shared by [KShelf] and
/// `KShelfBlock`.
class ShelfDragRow extends StatefulWidget {
  const ShelfDragRow({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.itemWidth,
    required this.padding,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double itemWidth;
  final EdgeInsetsGeometry padding;

  @override
  State<ShelfDragRow> createState() => _ShelfDragRowState();
}

class _ShelfDragRowState extends State<ShelfDragRow> {
  bool _dragging = false;

  void _setDragging(bool value) {
    if (mounted && _dragging != value) setState(() => _dragging = value);
  }

  @override
  Widget build(BuildContext context) {
    final base = ScrollConfiguration.of(context);
    final behavior = base.copyWith(
      scrollbars: false,
      dragDevices: {...base.dragDevices, PointerDeviceKind.mouse},
    );
    return MouseRegion(
      cursor: _dragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
      child: Listener(
        onPointerDown: (e) => _setDragging(
          e.kind == PointerDeviceKind.mouse && e.buttons == kPrimaryMouseButton,
        ),
        onPointerUp: (_) => _setDragging(false),
        onPointerCancel: (_) => _setDragging(false),
        child: ScrollConfiguration(
          behavior: behavior,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: widget.padding,
            itemCount: widget.itemCount,
            separatorBuilder: (_, _) => const KGap(KSpace.x3),
            itemBuilder: (context, i) => SizedBox(
              width: widget.itemWidth,
              child: widget.itemBuilder(context, i),
            ),
          ),
        ),
      ),
    );
  }
}
