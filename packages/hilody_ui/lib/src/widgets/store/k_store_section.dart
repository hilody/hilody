import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../setup/setup_section.dart';
import 'k_card_slice.dart';
import 'k_store_grid.dart';

/// One section of a store list: a heading (title, optional ⓘ hint, optional
/// action button) followed by its items as card-sliced rows ([KStoreSection.rows])
/// or a responsive card grid ([KStoreSection.grid]).
///
/// An empty section (`itemCount == 0`) is omitted unless [emptyReplacement] is
/// provided (for example, the "No repository yet" guide card in place of the
/// Available section).
class KStoreSection {
  /// Section whose items are rows wrapped in [KCardSlice].
  const KStoreSection.rows({
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    this.itemKey,
    this.hint,
    this.hintTooltip,
    this.hintTitle,
    this.action,
    this.emptyReplacement,
  }) : isGrid = false,
       gridSpacing = KSpace.x3,
       gridChildAspectRatio = 1,
       gridTileAspect = null,
       gridFooterExtent = 0;

  /// Section whose items are cards laid out in a [KStoreGrid] (2 columns mobile,
  /// 4 desktop; 1 / 2 at 200 % text).
  const KStoreSection.grid({
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    this.itemKey,
    this.hint,
    this.hintTooltip,
    this.hintTitle,
    this.action,
    this.emptyReplacement,
    this.gridSpacing = KSpace.x3,
    this.gridChildAspectRatio = 1,
    this.gridTileAspect,
    this.gridFooterExtent = 0,
  }) : isGrid = true;

  final String title;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final Key Function(int index)? itemKey;
  final String? hint;
  final String? hintTooltip;
  final String? hintTitle;
  final Widget? action;
  final Widget? emptyReplacement;
  final bool isGrid;
  final double gridSpacing;
  final double gridChildAspectRatio;
  final double? gridTileAspect;
  final double gridFooterExtent;
}

/// Builds the slivers for [sections] (hiding empty sections unless they carry
/// an [KStoreSection.emptyReplacement]) and an optional [footer], separated by
/// [gap].
List<Widget> buildKStoreSectionSlivers(
  List<KStoreSection> sections, {
  Widget? footer,
  double gap = KSpace.x5,
}) {
  final blocks = <List<Widget>>[
    for (final section in sections)
      if (section.itemCount > 0)
        _sectionSlivers(section)
      else if (section.emptyReplacement != null)
        [SliverToBoxAdapter(child: section.emptyReplacement!)],
    if (footer != null) [SliverToBoxAdapter(child: footer)],
  ];
  final spacer = SliverToBoxAdapter(child: KGap(gap));
  return [
    for (var i = 0; i < blocks.length; i++) ...[
      if (i > 0) spacer,
      ...blocks[i],
    ],
  ];
}

List<Widget> _sectionSlivers(KStoreSection section) {
  final heading = SliverToBoxAdapter(
    child: SetupSection(
      card: false,
      title: Text(section.title),
      hint: section.hint,
      hintTooltip: section.hintTooltip,
      hintTitle: section.hintTitle,
      action: section.action,
      children: const [],
    ),
  );
  if (section.isGrid) {
    return [
      heading,
      KStoreGrid(
        itemCount: section.itemCount,
        spacing: section.gridSpacing,
        childAspectRatio: section.gridChildAspectRatio,
        tileAspect: section.gridTileAspect,
        footerExtent: section.gridFooterExtent,
        itemBuilder: (context, index) {
          final child = section.itemBuilder(context, index);
          final key = section.itemKey?.call(index);
          return key == null ? child : KeyedSubtree(key: key, child: child);
        },
      ),
    ];
  }
  return [
    heading,
    SliverList.builder(
      itemCount: section.itemCount,
      itemBuilder: (context, index) => KCardSlice(
        key: section.itemKey?.call(index),
        first: index == 0,
        last: index == section.itemCount - 1,
        child: section.itemBuilder(context, index),
      ),
    ),
  ];
}
