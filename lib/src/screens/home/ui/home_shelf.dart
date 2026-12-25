import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';

/// Which card a Home shelf holds; the row height follows from it.
enum HomeCardKind { song, album, artist }

/// One Home shelf: a [KShelf] with the page's size and gutter rules.
///
/// [rows] is null while nothing was read (or what was read belongs to another
/// chip). The caller says by [loading] whether a read is still on its way:
/// then the row shows placeholder tiles; null rows without [loading] (the
/// first read failed) leave a blank row of the same height, nothing else. A
/// failed re-read never reaches here: the caller keeps passing the old rows.
class HomeShelf<T> extends StatelessWidget {
  const HomeShelf({
    super.key,
    required this.title,
    required this.kind,
    required this.rows,
    required this.loading,
    required this.emptyText,
    required this.onSeeAll,
    required this.card,
    this.below,
    this.gutter,
  });

  final String title;
  final HomeCardKind kind;
  final List<T>? rows;
  final bool loading;

  /// The line of a finished empty shelf; null leaves the blank row.
  final String? emptyText;
  final VoidCallback? onSeeAll;
  final Widget Function(BuildContext context, List<T> rows, int index) card;

  /// Under the title (the Mới thêm chips).
  final Widget? below;

  /// Side padding inside the scrolling row; null: the page gutter.
  final double? gutter;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final width = KLayout.shelfCard(
      FormFactor.of(context),
      MediaQuery.textScalerOf(context),
    );
    final footer = switch (kind) {
      HomeCardKind.song => KGridCard.footerExtent(
        scaler,
        filled: true,
        detail: true,
      ),
      HomeCardKind.album => KGridCard.footerExtent(scaler, filled: true),
      HomeCardKind.artist => KGridCard.footerExtent(scaler),
    };
    final loaded = rows;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x2, bottom: KSpace.x4),
      child: KShelf(
        title: title,
        itemCount: loaded?.length ?? 0,
        itemWidth: width,
        height: width + footer,
        padding: EdgeInsets.symmetric(
          horizontal: gutter ?? libraryGutter(context),
        ),
        onSeeAll: onSeeAll,
        seeAllTooltip: l10n.libraryShelfSeeAll,
        seeAllLabel: l10n.onlineSeeAllOf(title),
        below: below,
        loading: loading && loaded == null,
        skeletonKind: switch (kind) {
          HomeCardKind.song => KShelfSkeletonKind.song,
          HomeCardKind.album => KShelfSkeletonKind.album,
          HomeCardKind.artist => KShelfSkeletonKind.artist,
        },
        emptyText: loaded == null ? null : emptyText,
        itemBuilder: (context, i) => card(context, loaded!, i),
      ),
    );
  }
}
