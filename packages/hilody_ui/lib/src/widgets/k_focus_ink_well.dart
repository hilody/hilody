import 'package:material_ui/material_ui.dart';

import 'k_focus_ring.dart';

/// Ink target with the same keyboard ring as menu rows.
class KFocusInkWell extends StatefulWidget {
  const KFocusInkWell({
    super.key,
    required this.borderRadius,
    required this.onTap,
    required this.child,
    this.onFocusChange,
    this.autofocus = false,
  });
  final BorderRadius borderRadius;
  final VoidCallback? onTap;
  final Widget child;
  final ValueChanged<bool>? onFocusChange;
  final bool autofocus;

  @override
  State<KFocusInkWell> createState() => _KFocusInkWellState();
}

class _KFocusInkWellState extends State<KFocusInkWell> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) => KFocusRing(
    focused: _focused,
    radius: widget.borderRadius,
    child: InkWell(
      autofocus: widget.autofocus,
      onFocusChange: (value) {
        setState(() => _focused = value);
        widget.onFocusChange?.call(value);
      },
      borderRadius: widget.borderRadius,
      onTap: widget.onTap,
      child: widget.child,
    ),
  );
}
