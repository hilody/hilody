import 'package:material_ui/material_ui.dart';

/// Fades a picture, badge or control of a disabled row to half. An [Icon]
/// without a colour of its own is left alone: it takes the row's disabled ink
/// from the icon theme. Always in the tree, so [child] keeps its state when
/// the row turns on or off. Package-private: not exported from the library.
class KRowFade extends StatelessWidget {
  const KRowFade({super.key, required this.off, required this.child});

  final bool off;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final child = this.child;
    final inked = child is Icon && child.color == null;
    return Opacity(opacity: off && !inked ? 0.5 : 1, child: child);
  }
}
