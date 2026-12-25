import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/list_view_prefs.dart';
import '../../state/browse/list_prefs_providers.dart';
import '../browse/library_list_scaffold.dart';
import '../browse/library_view_toggle.dart';

/// Left group of the bar of Albums, Artists, Genres and Languages: the count
/// (`6 / 34 artists` while filtering).
class CollectionBarLeading extends StatelessWidget {
  const CollectionBarLeading({super.key, required this.text});

  /// The count, already worded.
  final String text;

  @override
  Widget build(BuildContext context) {
    final big = isBigText(MediaQuery.textScalerOf(context));
    return Text(
      text,
      maxLines: big ? null : 1,
      overflow: big ? null : TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelLarge
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
  }
}

/// The grid / list switch of a list that has two layouts, for the bar.
class CollectionViewSwitch extends ConsumerWidget {
  const CollectionViewSwitch({
    super.key,
    required this.list,
    required this.view,
  });

  final BrowseList list;
  final CollectionView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return LibraryViewToggle<CollectionView>(
      value: view,
      options: [
        ViewOption(CollectionView.grid, KIcons.grid, l10n.libraryViewGrid),
        ViewOption(CollectionView.list, KIcons.list, l10n.libraryViewList),
      ],
      onChanged: (v) =>
          ref.read(libraryListViewsProvider.notifier).setView(list, v),
    );
  }
}

/// Builds the body of a list fed by a provider's [async] value.
///
/// - Value present (also while a newer answer reloads): `data(items)`.
/// - Error: a short "load failed" message replaces the rows.
/// - No value yet (first load): skeleton rows when [skeletonRows] (round
///   covers when [roundCover], for artists), otherwise nothing.
///
/// [skeletonHeader] is what the loaded list draws above its rows; it is
/// repeated above the skeleton rows.
Widget collectionBody<T>(
  BuildContext context,
  AsyncValue<List<T>> async,
  Widget Function(List<T> items) data, {
  bool skeletonRows = false,
  bool roundCover = false,
  Widget? skeletonHeader,
}) {
  final items = async.value;
  if (items != null && !async.hasError) return data(items);
  if (async.hasError) {
    return Center(
      child: Text(
        AppLocalizations.of(context).libraryLoadFailed,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
  if (skeletonRows) {
    return KMediaCardSkeletonList(
      horizontalPadding: libraryRowGutter(context),
      roundCover: roundCover,
      header: skeletonHeader,
    );
  }
  return const SizedBox.shrink();
}

/// Count text of a list: `34 albums`, or `6 / 34 albums` while filtering.
String collectionCountText({
  required int? shown,
  required int? total,
  required bool filtering,
  required String Function(int count) plain,
  required String unit,
  required AppLocalizations l10n,
}) {
  if (shown == null) return '';
  if (filtering && total != null) {
    return l10n.libraryCountOf(shown, total, unit);
  }
  return plain(shown);
}

/// Colour seed of a language, shared by its grid tile and its list row. The
/// unknown language (null code) has a fixed seed.
String languageColorSeed(String? code) => code ?? '_unknown';

/// Icon block of a genre or language row: a [KMediaCard.coverSize] square with
/// rounded corners and a centred icon.
class CategoryIcon extends StatelessWidget {
  /// Genre block: colours seeded by [genre], the same as its grid tile.
  const CategoryIcon.genre({super.key, required String this.genre})
    : icon = KIcons.genres;

  /// Language block: colours seeded by [languageColorSeed] of [code], the
  /// same as its grid tile; the "unknown" language (null code) shows the help
  /// icon.
  CategoryIcon.language({super.key, required String? code})
    : genre = languageColorSeed(code),
      icon = code == null ? KIcons.help : KIcons.languages;

  /// Seed of the colours of the block (genre name or language seed).
  final String? genre;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final seed = genre;
    final colors = seed == null
        ? null
        : KCoverPlaceholderColors.of(seed, Theme.of(context).brightness);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors?.fill ?? scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: SizedBox.square(
        dimension: KMediaCard.coverSize,
        child: Icon(icon, color: colors?.ink ?? scheme.onSecondaryContainer),
      ),
    );
  }
}
