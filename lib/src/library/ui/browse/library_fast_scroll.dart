import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/list_sections.dart';
import '../../domain/browse/list_sort.dart';
import '../../state/browse/selection_providers.dart';
import '../selection/selection_inset.dart';
import 'library_list_scaffold.dart';
import 'fast_scroll_wiring.dart';
import 'section_labels.dart';

/// What the rows of a fast-scrolled list are, for the jump sheet's second
/// line and the count on a group tile.
enum LibraryUnit { songs, albums, artists, genres, folders, items }

/// Builds the scroll view of a [LibraryFastScroll]: it must use the
/// controller, and each list sliver reports to its target (in scroll order).
typedef FastScrollViewBuilder = Widget Function(
  BuildContext context,
  ScrollController controller,
  List<KFastScrollTargetController> targets,
);

/// A library list with the shell's fast scroller: owns the scroll controller
/// and one target per list sliver, turns the groups into labels, and words the
/// jump sheet and the type-ahead hint. Every Library tab goes through it, so
/// the texts and the desktop inset are decided in one place.
class LibraryFastScroll extends ConsumerStatefulWidget {
  const LibraryFastScroll({
    super.key,
    required this.targetCount,
    required this.sections,
    required this.sort,
    required this.total,
    required this.unit,
    required this.songs,
    required this.builder,
    this.onTypeAhead,
    this.enabled = true,
    this.reveal,
  });

  /// List slivers in the scroll view the scroller must know.
  final int targetCount;

  /// One [ListSections] per target, in scroll order; every target has groups
  /// or none has.
  final List<ListSections> sections;

  /// First criterion of the order: names the groups ("Sorted by ...") and the
  /// column the type-ahead matches.
  final SortCriterion sort;

  /// Rows over every target, for the sheet's second line.
  final int total;
  final LibraryUnit unit;

  /// The rows are songs: a type-ahead on a number or a date matches titles.
  final bool songs;

  /// Finds the global row index for a typed prefix; null: no type-ahead.
  final Future<int?> Function(String prefix)? onTypeAhead;
  final bool enabled;

  /// A row to bring into view and tint once (the folder a move up left).
  final KFastScrollReveal? reveal;
  final FastScrollViewBuilder builder;

  @override
  ConsumerState<LibraryFastScroll> createState() => _LibraryFastScrollState();
}

class _LibraryFastScrollState extends ConsumerState<LibraryFastScroll> {
  late final LibraryFastScrollModel _model = LibraryFastScrollModel(
    widget.targetCount,
  );

  @override
  void didUpdateWidget(LibraryFastScroll old) {
    super.didUpdateWidget(old);
    _model.targetCount = widget.targetCount;
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _model
      .config(
        context,
        ref,
        sections: widget.sections,
        sort: widget.sort,
        total: widget.total,
        unit: widget.unit,
        songs: widget.songs,
        onTypeAhead: widget.onTypeAhead,
        enabled: widget.enabled,
        reveal: widget.reveal,
      )
      .wrap(widget.builder(context, _model.controller, _model.targets));
}

/// The scroll controller, the targets and the labelled groups of one fast
/// scrolled library list, and the one place that words its texts and sets its
/// desktop inset. [LibraryFastScroll] holds one for a tab; a detail page that
/// scrolls inside a `KDetailLayout` holds one and hands [config] to the layout.
/// Owned by a State; call [dispose] with it.
class LibraryFastScrollModel {
  LibraryFastScrollModel(int targetCount)
    : _targetCount = targetCount,
      targets = _newTargets(targetCount);

  final ScrollController controller = ScrollController();

  /// One per list sliver of the scroll view, in scroll order.
  List<KFastScrollTargetController> targets;
  int _targetCount;

  // The labelled groups, rebuilt only when the groups or the language change
  // (a page rebuild does not walk 100k rows again).
  List<ListSections>? _sourceSections;
  String? _sourceLocale;
  KFastScrollSections? _labelled;

  static List<KFastScrollTargetController> _newTargets(int count) =>
      List.generate(
        count,
        (_) => KFastScrollTargetController(),
        growable: false,
      );

  set targetCount(int count) {
    if (count == _targetCount) return;
    _targetCount = count;
    targets = _newTargets(count);
  }

  void dispose() => controller.dispose();

  KFastScrollSections _sectionsFor(
    AppLocalizations l10n,
    List<ListSections> source,
  ) {
    final same =
        _sourceSections != null &&
        _sourceLocale == l10n.localeName &&
        _sourceSections!.length == source.length &&
        [
          for (var i = 0; i < source.length; i++)
            identical(_sourceSections![i], source[i]),
        ].every((e) => e);
    if (!same) {
      _sourceSections = source;
      _sourceLocale = l10n.localeName;
      _labelled = toFastScrollSections(source, l10n);
    }
    return _labelled!;
  }

  /// The scroller's parameters for the current groups and sort. Watches the
  /// selection panel on desktop, so call it from `build`.
  KFastScrollerConfig config(
    BuildContext context,
    WidgetRef ref, {
    required List<ListSections> sections,
    required SortCriterion sort,
    required int total,
    required LibraryUnit unit,
    required bool songs,
    Future<int?> Function(String prefix)? onTypeAhead,
    bool enabled = true,
    KFastScrollReveal? reveal,
  }) {
    final l10n = AppLocalizations.of(context);
    final labelled = _sectionsFor(l10n, sections);
    final unitText = switch (unit) {
      LibraryUnit.songs => l10n.libraryUnitSongs,
      LibraryUnit.albums => l10n.libraryUnitAlbums,
      LibraryUnit.artists => l10n.libraryUnitArtists,
      LibraryUnit.genres => l10n.libraryUnitGenres,
      LibraryUnit.folders => l10n.libraryUnitFolders,
      LibraryUnit.items => l10n.libraryUnitItems,
    };
    final String Function(int) countLabel = switch (unit) {
      LibraryUnit.songs => l10n.librarySongCount,
      LibraryUnit.albums => l10n.libraryAlbumCount,
      LibraryUnit.artists => l10n.libraryArtistCount,
      LibraryUnit.genres => l10n.libraryGenreCount,
      LibraryUnit.folders => l10n.libraryFolderCount,
      LibraryUnit.items => l10n.libraryItemCount,
    };
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final scaler = MediaQuery.textScalerOf(context);
    // The hint sits above the floating selection panel (desktop).
    final inset = desktop
        ? ref.watch(
            librarySelectionProvider.select(
              (s) => selectionPanelInset(context, s, scaler),
            ),
          )
        : 0.0;
    return KFastScrollerConfig(
      controller: controller,
      targets: targets,
      semanticLabel: l10n.libraryFastScrollLabel,
      sections: labelled.isEmpty ? null : labelled,
      jumpSheet: labelled.isEmpty
          ? null
          : fastScrollSheetTexts(
              l10n,
              sort: sort,
              total: total,
              unit: unitText,
              countLabel: countLabel,
            ),
      onTypeAhead: onTypeAhead,
      typeAheadTip: typeAheadTip(l10n, typeAheadWhat(l10n, sort, songs: songs)),
      typeAheadIgnored: typeAheadIgnored,
      typeAheadTipInset: inset,
      enabled: enabled,
      reveal: reveal,
    );
  }
}

/// Fixed-extent media rows in the row gutter as a sliver the fast scroller
/// covers through [target]; every row can take the keyboard focus a jump hands
/// over. The rows of every Library list that is not the song list.
Widget fastScrollRowsSliver(
  BuildContext context, {
  required KFastScrollTargetController target,
  required int count,
  required IndexedWidgetBuilder builder,
}) {
  final extent = KMediaCard.extentOf(MediaQuery.textScalerOf(context));
  return KFastScrollTarget(
    controller: target,
    itemCount: count,
    itemExtent: extent,
    sliver: SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
      sliver: SliverFixedExtentList(
        itemExtent: extent,
        delegate: SliverChildBuilderDelegate(
          (context, i) =>
              KFastScrollRowFocus(index: i, child: builder(context, i)),
          childCount: count,
          addAutomaticKeepAlives: false,
        ),
      ),
    ),
  );
}

/// A [KCollectionGrid] the fast scroller covers through [target]: the grid
/// reports its columns and row step, each tile takes the focus a jump hands
/// over.
Widget fastScrollGrid({
  required KFastScrollTargetController target,
  required int itemCount,
  required IndexedWidgetBuilder itemBuilder,
  double? mobileMinTileWidth,
  double? desktopMinTileWidth,
  double? maxTileWidth,
  double tileAspect = 1,
  double footerExtent = 0,
  double spacing = KSpace.x3,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: KSpace.x4),
  bool widenForBigText = true,
}) => KFastScrollTarget(
  controller: target,
  sliver: KCollectionGrid(
    fastScrollTarget: target,
    itemCount: itemCount,
    mobileMinTileWidth: mobileMinTileWidth,
    desktopMinTileWidth: desktopMinTileWidth,
    maxTileWidth: maxTileWidth,
    tileAspect: tileAspect,
    footerExtent: footerExtent,
    spacing: spacing,
    padding: padding,
    widenForBigText: widenForBigText,
    itemBuilder: (context, i) =>
        KFastScrollRowFocus(index: i, child: itemBuilder(context, i)),
  ),
);
