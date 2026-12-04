import 'package:material_ui/material_ui.dart';

/// A lazily built list inside a sheet body that already scrolls: the list gets
/// a fixed share of the window height ([heightFactor], 0.6 by default) so its
/// rows build only while they are near the screen (a screen of cards that each
/// decode an image must not build all of them at once). The size is read here
/// so screens never touch the window size themselves.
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
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * heightFactor,
    child: ListView.builder(itemCount: itemCount, itemBuilder: itemBuilder),
  );
}
