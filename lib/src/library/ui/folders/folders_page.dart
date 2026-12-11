import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/text/text_fold.dart';
import '../../domain/browse/folder_tree.dart';
import '../../domain/browse/list_sections.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/library_tabs.dart';
import '../../state/browse/list_prefs_providers.dart';
import '../../domain/browse/natural_compare.dart';
import '../browse/fast_scroll_wiring.dart';
import '../browse/library_fast_scroll.dart';
import '../browse/library_list_frame.dart';
import '../browse/library_list_scaffold.dart';
import '../collections/collection_parts.dart';
import '../songs/song_list.dart';
import 'folder_back.dart';
import 'folder_bar.dart';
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
/// climbs one level at a time. [entry] is the level the page was opened at; it
/// rides through every replace as the route's `extra`.
class FoldersPage extends ConsumerWidget {
  const FoldersPage({super.key, required this.location, required this.entry});

  final FolderLocation location;
  final FolderLocation entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(
      libraryListViewsProvider.select((v) => v.folderView),
    );
    final compact = ref.watch(compactFoldersProvider);
    final key = (location: location, view: view, compact: compact);
    void open(FolderLocation to) => moveToFolder(context, to, entry: entry);
    return LibraryListScaffold(
      tab: LibraryTab.folders,
      child: LibraryListFrame(
        list: BrowseList.folders,
        filterHint: l10n.libraryFilterFoldersHint,
        viewBuilder: (context, input) =>
            FoldersViewSwitch(placeKey: key, open: open),
        builder: (context, input) => (
          leading: FoldersBarLeading(placeKey: key, input: input, open: open),
          body: _FoldersBody(
            placeKey: key,
            input: input,
            entry: entry,
            open: open,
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
    required this.open,
  });

  final FolderPlaceKey placeKey;
  final LibraryListInput input;
  final FolderLocation entry;
  final FolderNavigator open;

  static const Widget _bottom = SelectionInsetSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return collectionBody<FolderPlace>(
      context,
      ref.watch(folderPlaceProvider(placeKey)).whenData((p) => [p]),
      (places) {
        final place = places.single;
        return FolderBackGuard(
          parent: place.parent,
          entry: entry,
          current: placeKey.location,
          filterOpen: input.filterOpen,
          child: _content(context, ref, place),
        );
      },
    );
  }

  Widget _content(BuildContext context, WidgetRef ref, FolderPlace place) {
    final l10n = AppLocalizations.of(context);
    switch (place) {
      case NoFoldersPlace():
        return const SizedBox.shrink();
      case RootsPlace(:final roots):
        final shown = [
          for (final r in roots)
            if (foldedContains(r.node.name, input.filter)) r,
        ];
        return CustomScrollView(
          slivers: [rootsSliver(context, ref, shown, open), _bottom],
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
        final scope = SongScope.folder(
          place.root.folder.sourceId,
          place.node.key,
          direct: true,
        );
        return SongList(
          // A new level starts at the top, with its own rows.
          key: ValueKey('level ${place.sourceUid}:${place.node.key}'),
          scope: scope,
          sort: folderSongSort,
          filter: input.filter,
          playContext: levelPlayContext(place),
          lead: SongListLead(
            count: rows.length,
            sections: level?.sections ?? ListSections.none,
            sort: input.sort.primary.criterion,
            // A name typed finds a sub-folder before any song.
            onTypeAhead: collectionTypeAhead<FolderRowItem>(
              () => rows,
              (r) => naturalKeyOf(r.label).folded,
            ),
            slivers: (target) => [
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
                    filter: input.filter,
                    direct: false,
                  ),
                ),
            ],
          ),
        );
      case FlatOpenPlace(:final root, :final node):
        final scope = SongScope.folder(
          root.folder.sourceId,
          node.key,
          direct: true,
        );
        final path = folderLocationLabel(l10n, root.folder, mobile: false);
        return SongList(
          key: ValueKey('flat ${root.folder.sourceUid}:${node.key}'),
          scope: scope,
          sort: folderSongSort,
          filter: input.filter,
          playContext: flatPlayContext(place),
          leadingSlivers: [
            SliverToBoxAdapter(
              child: FolderSongsHeader(
                scope: scope,
                filter: input.filter,
                direct: true,
                pathLine: node.key.isEmpty ? path : '$path/${node.key}',
              ),
            ),
          ],
        );
    }
  }
}
