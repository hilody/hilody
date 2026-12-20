import 'package:material_ui/material_ui.dart';

import 'k_focus_ring.dart';

/// Ink target with the same keyboard ring as menu rows.
class KFocusInkWell extends StatefulWidget {
  const KFocusInkWell({
    super.key,
    required this.borderRadius,
    required this.onTap,
    required this.child,
  });
  final BorderRadius borderRadius;
  final VoidCallback? onTap;
  final Widget child;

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
      onFocusChange: (value) => setState(() => _focused = value),
      borderRadius: widget.borderRadius,
      onTap: widget.onTap,
      child: widget.child,
    ),
  );
}
