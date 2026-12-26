import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/text/text_fold.dart';
import '../../../media/domain/play_context.dart';
import '../../domain/browse/song_scope.dart';
import '../../state/browse/song_list_providers.dart';
import '../browse/library_list_frame.dart';
import '../browse/library_list_scaffold.dart';
import '../collections/collection_parts.dart';
import 'folder_breadcrumb.dart';
import 'folder_place.dart';
import 'folder_play.dart';
import 'folder_sections.dart';
import 'folder_slivers.dart';

/// Play context of a level of the tree view.
PlayContext levelPlayContext(LevelPlace place) =>
    folderPlayContext(place.sourceUid, place.node.key, place.node.name);

/// Song scope of the direct songs of a level of the tree view.
SongScope levelSongScope(LevelPlace place) => SongScope.folder(
  place.root.source.sourceId,
  place.node.key,
  direct: place.root.source.directOnly(place.node.key),
);

/// Play context of a folder opened from the flat list.
PlayContext flatPlayContext(FlatOpenPlace place) => folderPlayContext(
  place.root.source.sourceUid,
  place.node.key,
  place.node.key.isEmpty ? place.root.node.name : place.node.name,
);

/// Filter count text of a folder level: `x / N folders · y / M songs`,
/// dropping any half whose unfiltered total is zero (empty when both are).
String folderFilterCounts(
  AppLocalizations l10n, {
  required int shownFolders,
  required int totalFolders,
  required int shownSongs,
  required int totalSongs,
}) => [
  if (totalFolders > 0)
    l10n.libraryCountOf(shownFolders, totalFolders, l10n.libraryUnitFolders),
  if (totalSongs > 0)
    l10n.libraryCountOf(shownSongs, totalSongs, l10n.libraryUnitSongs),
].join(' · ');

/// Desktop filter count line sliver right below the filter field.
Widget folderCountSliver(BuildContext context, {required Widget child}) {
  final gutter = libraryBarGutter(context);
  return SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
      child: Semantics(liveRegion: true, child: child),
    ),
  );
}

/// Filter count of a [LevelPlace] (`x / N folders · y / M songs`), holding the
/// last loaded song count for the same [levelSongScope] while a newer filter
/// key loads so the bar does not flicker and the desktop line keeps its height.
class FolderFilterCount extends ConsumerStatefulWidget {
  const FolderFilterCount({
    super.key,
    required this.placeKey,
    required this.place,
    required this.input,
    required this.desktop,
  });

  final FolderPlaceKey placeKey;
  final LevelPlace place;
  final LibraryListInput input;
  final bool desktop;

  @override
  ConsumerState<FolderFilterCount> createState() => _FolderFilterCountState();
}

class _FolderFilterCountState extends ConsumerState<FolderFilterCount> {
  late SongScope _scope = levelSongScope(widget.place);
  int? _lastSongs;

  @override
  void didUpdateWidget(covariant FolderFilterCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    final scope = levelSongScope(widget.place);
    if (scope != _scope || widget.input.filter.isEmpty) {
      _scope = scope;
      _lastSongs = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final node = widget.place.node;
    final totalFolders = node.children.length;
    final totalSongs = node.directSongs;
    if (totalFolders == 0 && totalSongs == 0) return const SizedBox.shrink();

    final shownFolders =
        ref
            .watch(
              levelRowsProvider((
                place: widget.placeKey,
                sort: widget.input.sort,
                filter: widget.input.filter,
              )),
            )
            ?.rows
            .length ??
        0;

    int? shownSongs;
    if (totalSongs == 0) {
      shownSongs = 0;
    } else if (widget.input.filter.isNotEmpty) {
      final loaded = ref
          .watch(
            songIdsProvider((
              scope: _scope,
              sort: folderSongSort(widget.input.sort),
              filter: widget.input.filter,
            )),
          )
          .value
          ?.length;
      if (loaded != null) _lastSongs = loaded;
      shownSongs = loaded ?? _lastSongs;
    }

    final text = shownSongs == null
        ? (widget.desktop
              ? ''
              : l10n.libraryFolderBarCounts(totalFolders, totalSongs))
        : folderFilterCounts(
            l10n,
            shownFolders: shownFolders,
            totalFolders: totalFolders,
            shownSongs: shownSongs,
            totalSongs: totalSongs,
          );
    return CollectionBarLeading(text: text);
  }
}

/// Left group of the Folders bar: the breadcrumb on desktop; on mobile, where
/// the header above holds the path, what the open folder holds (the count in
/// the flat list).
class FoldersBarLeading extends ConsumerWidget {
  const FoldersBarLeading({
    super.key,
    required this.placeKey,
    required this.input,
    required this.jump,
  });

  final FolderPlaceKey placeKey;
  final LibraryListInput input;

  /// A move up to a level of the path (it tints the folder left).
  final FolderNavigator jump;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final place = ref.watch(folderPlaceProvider(placeKey)).value;
    if (place == null || place is NoFoldersPlace) {
      return const SizedBox.shrink();
    }

    if (place is FlatListPlace) {
      final shown =
          ref
              .watch(
                flatRowsProvider((
                  place: placeKey,
                  sort: input.sort,
                  filter: input.filter,
                )),
              )
              ?.length ??
          0;
      return CollectionBarLeading(
        text: collectionCountText(
          shown: shown,
          total: place.folders.length,
          filtering: input.filter.isNotEmpty,
          plain: l10n.libraryFolderCount,
          unit: l10n.libraryUnitFolders,
          l10n: l10n,
        ),
      );
    }
    if (!mobile) {
      return FolderBreadcrumb(
        segments: folderSegments(l10n, place, mobile: false, jump: jump),
      );
    }
    final filtering = input.filter.isNotEmpty;
    return switch (place) {
      RootsPlace(:final roots) => CollectionBarLeading(
        text: filtering
            ? l10n.libraryCountOf(
                roots
                    .where((r) => foldedContains(r.node.name, input.filter))
                    .length,
                roots.length,
                l10n.libraryUnitMusicFolders,
              )
            : l10n.libraryMusicFolderCount(roots.length),
      ),
      LevelPlace(:final node) =>
        node.children.isEmpty && node.directSongs == 0
            ? const SizedBox.shrink()
            : filtering
            ? FolderFilterCount(
                placeKey: placeKey,
                place: place,
                input: input,
                desktop: false,
              )
            : CollectionBarLeading(
                text: l10n.libraryFolderBarCounts(
                  node.children.length,
                  node.directSongs,
                ),
              ),
      FlatOpenPlace(:final node) => CollectionBarLeading(
        text: l10n.librarySongCount(node.directSongs),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}
