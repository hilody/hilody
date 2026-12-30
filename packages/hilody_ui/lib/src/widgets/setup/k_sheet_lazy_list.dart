import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A lazily built list inside a sheet body: it is as tall as its rows, at most
/// 75 % of the room left on screen (the window minus the keyboard) and never
/// past the parent's own bound, so its rows are created only while they are
/// near the screen (a screen of cards that each decode an image must not create
/// all of them at once). Sizes are read here so screens never touch the window
/// size themselves.
class KSheetLazyList extends StatelessWidget {
  const KSheetLazyList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final room = math.max(0.0, media.size.height - media.viewInsets.vertical);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: room * .75),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      ),
    );
  }
}
