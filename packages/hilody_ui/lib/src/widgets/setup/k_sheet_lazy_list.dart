import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A lazily built list inside a sheet body that already scrolls: the list gets
/// a fixed share of the room left on screen ([heightFactor], 0.6 by default)
/// so its rows are created only while they are near the screen (a screen of
/// cards that each decode an image must not create all of them at once). The
/// room is the window minus the keyboard, lowered to the parent's bounded
/// height when the sheet limits it. Sizes are read here so screens never touch
/// the window size themselves.
class KSheetLazyList extends StatelessWidget {
  const KSheetLazyList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.heightFactor = 0.6,
  }) : assert(heightFactor > 0 && heightFactor <= 1);

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double heightFactor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final media = MediaQuery.of(context);
      var room = math.max(0.0, media.size.height - media.viewInsets.vertical);
      if (constraints.hasBoundedHeight && constraints.maxHeight < room) {
        room = constraints.maxHeight;
      }
      return SizedBox(
        height: room * heightFactor,
        child: ListView.builder(itemCount: itemCount, itemBuilder: itemBuilder),
      );
    },
  );
}
