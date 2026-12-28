import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/text/text_fold.dart';
import '../../domain/browse/folder_tree.dart';
import '../../domain/browse/list_sections.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/library_tabs.dart';
import '../../domain/browse/list_view_prefs.dart';
import '../../state/browse/folder_providers.dart';
import '../../state/browse/list_prefs_providers.dart';
import '../../state/browse/song_list_providers.dart';
import '../../state/music_folders_providers.dart';
import '../../domain/browse/natural_compare.dart';
import '../browse/fast_scroll_wiring.dart';
import '../browse/library_fast_scroll.dart';
import '../browse/library_list_frame.dart';
import '../browse/library_list_scaffold.dart';
import '../collections/collection_parts.dart';
import '../songs/song_list.dart';
import 'folder_back.dart';
import 'folder_bar.dart';
import 'folder_header_row.dart';
import 'folder_reveal.dart';
import 'folders_view_switch.dart';
import 'folder_locations.dart';
import '../selection/selection_inset.dart';
import 'folder_place.dart';
import 'folder_sections.dart';
import 'folder_slivers.dart';
import 'folder_tile.dart';

/// The Folders list: levels of the music folders one at a time, or every
/// folder that holds songs in a flat list.
///
/// [location] is read from the URL. Moving between levels replaces the page,
/// so a Folders page pushed from elsewhere keeps the page below it, and Back
/// climbs one level at a time. [entry] is the level the page was opened at;
/// it rides through every replace as the route's `extra`, with [left], the
/// folder a move up just left (the level shows it: scrolled to, then tinted).
class FoldersPage extends ConsumerWidget {
  const FoldersPage({
    super.key,
    required this.location,
    required this.entry,
    this.left,
    this.keepFilter = false,
  });

  final FolderLocation location;
  final FolderLocation entry;
  final FolderLocation? left;
  final bool keepFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(
      libraryListViewsProvider.select((v) => v.folderView),
    );
    final compact = ref.watch(compactFoldersProvider);
    final key = (location: location, view: view, compact: compact);
    // A row tap, a menu link or the view switch moves sideways or down: no
    // folder was left. Only a move up carries the folder it left.
    void open(FolderLocation to) => moveToFolder(context, to, entry: entry);
    void openKeep(FolderLocation to) =>
        moveToFolder(context, to, entry: entry, keepFilter: true);
    void searchAll() =>
        unawaited(switchFolderView(ref, context, FolderView.flat, openKeep));
    void openUp(FolderLocation to) {
      final place = ref.read(folderPlaceProvider(key)).value;
      moveToFolder(
        context,
        to,
        entry: entry,
        left: (place == null ? null : placeLocation(place)) ?? location,
      );
    }

    return LibraryListScaffold(
      tab: LibraryTab.folders,
      child: LibraryListFrame(
        list: BrowseList.folders,
        filterHint: l10n.libraryFilterFoldersHint,
        filterScope: location,
        keepFilter: keepFilter,
        viewBuilder: (context, input) =>
            FoldersViewSwitch(placeKey: key, open: openKeep),
        headerBuilder: (context, input) =>
            FormFactor.of(context) == FormFactor.mobile
            ? FolderHeaderRow(placeKey: key, openUp: openUp)
            : null,
        builder: (context, input) => (
          leading: FoldersBarLeading(placeKey: key, input: input, jump: openUp),
          body: _FoldersBody(
            placeKey: key,
            input: input,
            entry: entry,
            left: left,
            open: open,
            onSearchAll: searchAll,
          ),
        ),
      ),
    );
  }
}

class _FoldersBody extends ConsumerWidget {
  const _FoldersBody({
    required this.placeKey,
    required this.input,
    required this.entry,
    required this.left,
    required this.open,
    required this.onSearchAll,
  });

  final FolderPlaceKey placeKey;
  final LibraryListInput input;
  final FolderLocation entry;
  final FolderLocation? left;
  final FolderNavigator open;
  final VoidCallback onSearchAll;

  static const Widget _bottom = SelectionInsetSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return collectionBody<FolderPlace>(
      context,
      ref.watch(folderPlaceProvider(placeKey)).whenData((p) => [p]),
      // The place is worked out from these two: they are what reads.
      onRetry: () {
        ref.invalidate(musicFoldersProvider);
        ref.invalidate(folderTreesProvider);
      },
      (places) {
        final place = places.single;
        return FolderBackGuard(
          parent: backOf(place, view: placeKey.view, entry: entry),
          entry: entry,
          current: placeKey.location,
          left: placeLocation(place),
          filterOpen: input.filterOpen,
          child: _content(context, ref, place),
        );
      },
    );
  }

  /// Reveals row [index] once per arrival: the id is the folder left.
  KFastScrollReveal? _reveal(int? index) {
    final id = left;
    return index == null || id == null
        ? null
        : KFastScrollReveal(index, id: id);
  }

  Widget _content(BuildContext context, WidgetRef ref, FolderPlace place) {
    final l10n = AppLocalizations.of(context);
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final filtering = input.filter.isNotEmpty;
    final songSort = folderSongSort(input.sort);
    switch (place) {
      case NoFoldersPlace():
        return const SizedBox.shrink();
      case RootsPlace(:final roots):
        final shown = [
          for (final r in roots)
            if (foldedContains(r.node.name, input.filter)) r,
        ];
        // No thumb, jump sheet or type-ahead: the scroller only brings the
        // folder just left into view.
        return LibraryFastScroll(
          targetCount: 1,
          enabled: false,
          sections: const [ListSections.none],
          sort: input.sort.primary.criterion,
          total: shown.length,
          unit: LibraryUnit.folders,
          songs: false,
          reveal: _reveal(rootsRevealIndex(shown, left)),
          builder: (context, scroll, targets) => CustomScrollView(
            controller: scroll,
            slivers: [
              if (!mobile && filtering)
                folderCountSliver(
                  context,
                  child: CollectionBarLeading(
                    text: l10n.libraryCountOf(
                      shown.length,
                      roots.length,
                      l10n.libraryUnitMusicFolders,
                    ),
                  ),
                ),
              rootsSliver(context, ref, shown, open, target: targets.single),
              if (filtering && shown.isEmpty)
                FolderNoMatch(
                  message: l10n.libraryFoldersNoMatch,
                  onSearchAll: onSearchAll,
                ),
              _bottom,
            ],
          ),
        );
      case FlatListPlace():
        final rowsKey = (
          place: placeKey,
          sort: input.sort,
          filter: input.filter,
        );
        final rows = ref.watch(flatRowsProvider(rowsKey)) ?? const [];
        return LibraryFastScroll(
          targetCount: 1,
          sections: [ref.watch(flatSectionsProvider(rowsKey))],
          sort: input.sort.primary.criterion,
          total: rows.length,
          unit: LibraryUnit.folders,
          songs: false,
          reveal: _reveal(flatRevealIndex(rows, left)),
          onTypeAhead: collectionTypeAhead<FlatFolder>(
            () => rows,
            (f) => naturalKeyOf(f.name).folded,
          ),
          builder: (context, scroll, targets) => CustomScrollView(
            controller: scroll,
            slivers: [
              flatFoldersSliver(
                context,
                ref,
                rows,
                open,
                target: targets.single,
              ),
              if (filtering && rows.isEmpty)
                FolderNoMatch(message: l10n.libraryFoldersNoMatch),
              _bottom,
            ],
          ),
        );
      case LevelPlace():
        final level = ref.watch(
          levelRowsProvider((
            place: placeKey,
            sort: input.sort,
            filter: input.filter,
          )),
        );
        final rows = level?.rows ?? const <FolderRowItem>[];
        final scope = levelSongScope(place);
        final freshSongs = !filtering
            ? null
            : place.node.directSongs == 0
            ? 0
            : ref
                  .watch(
                    songIdsProvider((
                      scope: scope,
                      sort: songSort,
                      filter: input.filter,
                    )),
                  )
                  .value
                  ?.length;
        return SongList(
          // A new level starts at the top, with its own rows.
          key: ValueKey('level ${place.sourceUid}:${place.node.key}'),
          scope: scope,
          sort: songSort,
          filter: input.filter,
          playContext: levelPlayContext(place),
          lead: SongListLead(
            count: rows.length,
            sections: level?.sections ?? ListSections.none,
            sort: input.sort.primary.criterion,
            reveal: _reveal(
              levelRevealIndex(rows, left, sourceUid: place.sourceUid),
            ),
            // A name typed finds a sub-folder before any song.
            onTypeAhead: collectionTypeAhead<FolderRowItem>(
              () => rows,
              (r) => naturalKeyOf(r.label).folded,
            ),
            slivers: (target) => [
              if (!mobile &&
                  filtering &&
                  (place.node.children.isNotEmpty ||
                      place.node.directSongs > 0))
                folderCountSliver(
                  context,
                  child: FolderFilterCount(
                    placeKey: placeKey,
                    place: place,
                    input: input,
                    desktop: true,
                  ),
                ),
              levelFoldersSliver(
                context,
                ref,
                place,
                rows,
                open,
                target: target,
              ),
              if (place.node.directSongs > 0)
                SliverToBoxAdapter(
                  child: FolderSongsHeader(
                    scope: scope,
                    sort: songSort,
                    filter: input.filter,
                    direct: false,
                  ),
                ),
              if (filtering && rows.isEmpty && freshSongs == 0)
                FolderNoMatch(
                  message: l10n.libraryFolderNoMatch,
                  onSearchAll: onSearchAll,
                ),
            ],
          ),
        );
      case FlatOpenPlace(:final root, :final node):
        final scope = SongScope.folder(
          root.source.sourceId,
          node.key,
          direct: root.source.directOnly(node.key),
        );
        final path = root.folder == null
            ? root.source.accountName
            : folderLocationLabel(l10n, root.folder!, mobile: false);
        return SongList(
          key: ValueKey('flat ${root.source.sourceUid}:${node.key}'),
          scope: scope,
          sort: songSort,
          filter: input.filter,
          playContext: flatPlayContext(place),
          leadingSlivers: [
            SliverToBoxAdapter(
              child: FolderSongsHeader(
                scope: scope,
                sort: songSort,
                filter: input.filter,
                direct: true,
                pathLine: node.key.isEmpty
                    ? path
                    // Such a key is an id; the node carries the folder's name.
                    : '$path/${root.source.songsDirectly ? node.name : node.key}',
              ),
            ),
          ],
        );
    }
  }
}
