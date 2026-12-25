import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import 'collections/k_scroll_ink_surface.dart';

/// Header that stays, inside the page gutter, over a body that scrolls with
/// an ink layer of its own. [maxWidth] centres both.
class KPageFrame extends StatelessWidget {
  const KPageFrame({
    super.key,
    required this.header,
    required this.child,
    this.maxWidth,
  });

  final Widget header;
  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final frame = Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: KLayout.gutterOf(context)),
          child: header,
        ),
        Expanded(child: KScrollInkSurface(child: child)),
      ],
    );
    final maxWidth = this.maxWidth;
    if (maxWidth == null) return frame;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: frame,
      ),
    );
  }
}
