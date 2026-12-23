import 'package:material_ui/material_ui.dart';

import 'cover_swipe.dart';

/// The ground behind the records: it does not slide, it cross fades to the
/// neighbour's by how far the row has gone ([CoverSwipe.distance]).
class SwipeCrossFade extends StatelessWidget {
  const SwipeCrossFade({
    super.key,
    required this.swipe,
    required this.current,
    this.previous,
    this.next,
  });

  final CoverSwipe swipe;
  final Widget current;
  final Widget? previous;
  final Widget? next;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: swipe,
    builder: (context, _) {
      final d = swipe.distance;
      final coming = d < 0 ? next : previous;
      return Stack(
        fit: StackFit.expand,
        children: [
          current,
          if (coming != null && d != 0)
            Opacity(opacity: d.abs(), child: coming),
        ],
      );
    },
  );
}
