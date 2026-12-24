import 'package:material_ui/material_ui.dart';

import 'cover_swipe.dart';

/// The ground behind the records: it does not slide, it cross fades to the
/// neighbour's by how far the row has gone ([CoverSwipe.distance]). The
/// neighbours' grounds are kept built off stage, so their pictures are ready.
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
      Widget neighbour(Key key, Widget ground, {required bool coming}) =>
          Offstage(
            key: key,
            offstage: !coming,
            child: Opacity(opacity: coming ? d.abs() : 1, child: ground),
          );
      return Stack(
        fit: StackFit.expand,
        children: [
          current,
          if (previous case final ground?)
            neighbour(const ValueKey(-1), ground, coming: d > 0),
          if (next case final ground?)
            neighbour(const ValueKey(1), ground, coming: d < 0),
        ],
      );
    },
  );
}
