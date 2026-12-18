import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../layout/large_text.dart';
import '../../tokens/k_space.dart';

/// Sliver card grid for store sections: 2 columns on mobile, 4 on desktop;
/// 1 column on mobile and 2 on desktop at 200 % text scale.
///
/// When [tileAspect] is set, each tile is `tileWidth * tileAspect +
/// footerExtent` tall (matching `KCollectionGrid`); otherwise [childAspectRatio]
/// governs the card shape.
class KStoreGrid extends StatelessWidget {
  const KStoreGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.spacing = KSpace.x3,
    this.childAspectRatio = 1,
    this.tileAspect,
    this.footerExtent = 0,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double spacing;
  final double childAspectRatio;
  final double? tileAspect;
  final double footerExtent;

  /// Column count for [shell] and [largeText].
  static int columnsFor(FormFactor shell, {required bool largeText}) =>
      switch (shell) {
        FormFactor.mobile => largeText ? 1 : 2,
        FormFactor.desktop => largeText ? 2 : 4,
      };

  @override
  Widget build(BuildContext context) {
    final columns = columnsFor(
      FormFactor.of(context),
      largeText: isLargeText(context),
    );
    final delegate = SliverChildBuilderDelegate(
      itemBuilder,
      childCount: itemCount,
      addAutomaticKeepAlives: false,
    );
    final aspect = tileAspect;
    if (aspect == null) {
      return SliverGrid(
        delegate: delegate,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: spacing,
          crossAxisSpacing: spacing,
          childAspectRatio: childAspectRatio,
        ),
      );
    }
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final tileWidth =
            (constraints.crossAxisExtent - spacing * (columns - 1)) / columns;
        return SliverGrid(
          delegate: delegate,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: spacing,
            crossAxisSpacing: spacing,
            mainAxisExtent: tileWidth * aspect + footerExtent,
          ),
        );
      },
    );
  }
}
