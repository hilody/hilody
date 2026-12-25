import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/list_view_prefs.dart';
import '../../domain/library_tabs.dart';
import '../../state/browse/collection_providers.dart';
import '../../state/browse/list_prefs_providers.dart';
import '../../state/browse/section_providers.dart';
import '../browse/fast_scroll_wiring.dart';
import '../browse/library_fast_scroll.dart';
import '../browse/library_list_frame.dart';
import '../browse/library_list_scaffold.dart';
import 'artist_tile.dart';
import '../selection/selection_inset.dart';
import 'collection_parts.dart';

/// The Artists list: a grid of round photos or rows, sorted and filtered,
/// switchable across Artists, Album artists, and Composers.
class ArtistsPage extends StatelessWidget {
  const ArtistsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LibraryListScaffold(
      tab: LibraryTab.artists,
      child: LibraryListFrame(
        list: BrowseList.artists,
        filterHint: l10n.libraryFilterArtistsHint,
        viewBuilder: (context, input) =>
            CollectionViewSwitch(list: BrowseList.artists, view: input.view),
        builder: (context, input) => (
          leading: _ArtistsLeading(input: input),
          body: _ArtistsBody(input: input),
        ),
      ),
    );
  }
}

CollectionViewKey _key(LibraryListInput input) =>
    (sort: input.sort, filter: input.filter);

String _roleLabel(AppLocalizations l10n, ArtistRole role) => switch (role) {
  ArtistRole.artist => l10n.libraryRoleArtist,
  ArtistRole.albumArtist => l10n.libraryRoleAlbumArtist,
  ArtistRole.composer => l10n.libraryRoleComposer,
};

IconData _roleIcon(ArtistRole role) => switch (role) {
  ArtistRole.artist => KIcons.artists,
  ArtistRole.albumArtist => KIcons.albumArtist,
  ArtistRole.composer => KIcons.artists,
};

class _ArtistsLeading extends ConsumerStatefulWidget {
  const _ArtistsLeading({required this.input});

  final LibraryListInput input;

  @override
  ConsumerState<_ArtistsLeading> createState() => _ArtistsLeadingState();
}

class _ArtistsLeadingState extends ConsumerState<_ArtistsLeading> {
  final GlobalKey _chipKey = GlobalKey();

  Future<void> _openRoleMenu(BuildContext context, ArtistRole current) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final pick = await showKSortPopover<ArtistRole>(
      context,
      anchor: _chipKey,
      criteria: [
        for (final r in const [
          ArtistRole.artist,
          ArtistRole.albumArtist,
          ArtistRole.composer,
        ])
          KSortCriterion(
            value: r,
            label: _roleLabel(l10n, r),
            icon: _roleIcon(r),
          ),
      ],
      selected: current,
    );
    if (pick case KSortPicked<ArtistRole>(:final value)) {
      await container.read(artistTabRoleProvider.notifier).set(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final role = ref.watch(artistTabRoleProvider);
    final shown = ref
        .watch(artistListProvider(_key(widget.input)))
        .value
        ?.length;
    final total = ref.watch(artistSummariesProvider).value?.length;
    final (plain, unit) = switch (role) {
      ArtistRole.artist => (l10n.libraryArtistCount, l10n.libraryUnitArtists),
      ArtistRole.albumArtist => (
        l10n.libraryAlbumArtistCount,
        l10n.libraryUnitAlbumArtists,
      ),
      ArtistRole.composer => (
        l10n.libraryComposerCount,
        l10n.libraryUnitComposers,
      ),
    };
    final label = _roleLabel(l10n, role);
    final count = collectionCountText(
      shown: shown,
      total: total,
      filtering: widget.input.filter.isNotEmpty,
      plain: plain,
      unit: unit,
      l10n: l10n,
    );
    // One chip like Namida: the count already names the role ("608 nghệ sĩ").
    final big = isBigText(MediaQuery.textScalerOf(context));
    final chip = ListSortChip(
      chipKey: _chipKey,
      label: count.isEmpty ? label : count,
      semanticLabel: count.isEmpty
          ? l10n.libraryArtistRoleLabel(label)
          : '${l10n.libraryArtistRoleLabel(label)}, $count',
      tooltip: l10n.libraryArtistRoleTooltip,
      maxWidth: big ? double.infinity : 240,
      wrap: big,
      minHeight: KListSortFilterBar.chipHeight,
      leadingIcon: _roleIcon(role),
      trailingIcon: KIcons.collapse,
      onTap: () => _openRoleMenu(context, role),
    );
    // At big text the chip keeps its own width: an Align would fill the bar
    // and always push the sort group to a second line.
    return big
        ? chip
        : Align(alignment: AlignmentDirectional.centerStart, child: chip);
  }
}

class _ArtistsBody extends ConsumerWidget {
  const _ArtistsBody({required this.input});

  final LibraryListInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gutter = libraryGutter(context);
    final scaler = MediaQuery.textScalerOf(context);
    final role = ref.watch(artistTabRoleProvider);
    final sections = ref.watch(artistSectionsProvider(_key(input)));
    return collectionBody(
      context,
      ref.watch(artistListProvider(_key(input))),
      onRetry: () => ref.invalidate(artistSummariesProvider),
      (artists) {
        final grid = input.view == CollectionView.grid;
        return LibraryFastScroll(
          key: ValueKey((input.view, role)),
          targetCount: 1,
          sections: [sections],
          sort: input.sort.primary.criterion,
          total: artists.length,
          unit: LibraryUnit.artists,
          songs: false,
          onTypeAhead: collectionTypeAhead<ArtistSummary>(
            () => artists,
            (a) => sortKeyOf(a.name),
          ),
          builder: (context, scroll, targets) => CustomScrollView(
            controller: scroll,
            slivers: [
              if (grid)
                fastScrollGrid(
                  target: targets.single,
                  itemCount: artists.length,
                  mobileMinTileWidth: 100,
                  desktopMinTileWidth: 160,
                  footerExtent: KGridCard.footerExtent(scaler),
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  itemBuilder: (context, i) =>
                      ArtistCard(artist: artists[i], role: role),
                )
              else
                fastScrollRowsSliver(
                  context,
                  target: targets.single,
                  count: artists.length,
                  builder: (context, i) =>
                      ArtistTile(artist: artists[i], role: role),
                ),
              const SelectionInsetSliver(),
            ],
          ),
        );
      },
      skeletonRows: input.view == CollectionView.list,
      roundCover: true,
    );
  }
}
