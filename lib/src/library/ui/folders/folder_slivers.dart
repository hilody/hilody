import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/folder_tree.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/sort_order.dart';
import '../../domain/browse/song_scope.dart';
import '../../state/browse/song_list_providers.dart';
import '../../state/cloud/cloud_account_states_impl.dart';
import '../browse/library_fast_scroll.dart';
import '../browse/library_list_scaffold.dart';
import '../menus/open_menu.dart';
import 'cloud_root_status.dart';
import 'folder_locations.dart';
import 'folder_place.dart';
import 'folder_play.dart';
import 'folder_tile.dart';

/// Moves the page to another level (a replace that keeps the entry level).
typedef FolderNavigator = void Function(FolderLocation to);

/// Sort of the songs listed inside a folder: by title, in the direction of the
/// list's sort bar (whatever criterion the folders above them use).
SortOrder folderSongSort(SortOrder bar) =>
    SortOrder.by(SortCriterion.title, descending: bar.primary.descending);

/// Rows of folders (and music folders) as a fixed-extent sliver with the
/// row gutter; [target] makes it a list the fast scroller covers.
Widget folderRowsSliver(
  BuildContext context, {
  required int count,
  required IndexedWidgetBuilder builder,
  KFastScrollTargetController? target,
}) {
  if (target != null) {
    return fastScrollRowsSliver(
      context,
      target: target,
      count: count,
      builder: builder,
    );
  }
  return SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
    sliver: SliverFixedExtentList(
      itemExtent: KMediaCard.extentOf(MediaQuery.textScalerOf(context)),
      delegate: SliverChildBuilderDelegate(
        builder,
        childCount: count,
        addAutomaticKeepAlives: false,
      ),
    ),
  );
}

/// The sub-folder rows of a level; a tap opens the folder (the end of a
/// merged chain) in place of this level.
Widget levelFoldersSliver(
  BuildContext context,
  WidgetRef ref,
  LevelPlace place,
  List<FolderRowItem> rows,
  FolderNavigator open, {
  KFastScrollTargetController? target,
}) {
  final l10n = AppLocalizations.of(context);
  return folderRowsSliver(
    context,
    target: target,
    count: rows.length,
    builder: (context, i) {
      final row = rows[i];
      final target = row.target;
      return FolderTile(
        title: row.label,
        chain: row.chain.length > 1,
        countLine: folderRowCounts(l10n, target),
        coverKey: row.chain.first.coverKey,
        seed: target.key,
        onPlay: () => playFolder(
          ref,
          context,
          folder: place.root.source,
          key: target.key,
          // The folder's own name, as its page's Play sends (a merged chain
          // shows "A › B" but plays as B).
          name: target.name,
        ),
        onMenu: ({bool viaKeyboard = false}) => openFolderMenu(
          context,
          folder: place.root.source,
          key: target.key,
          name: row.label,
          subfolders: target.subfolders,
          excludeKey: row.chain.length > 1 ? row.chain.first.key : null,
          viaKeyboard: viaKeyboard,
        ),
        onTap: () =>
            open(FolderLocation(sourceUid: place.sourceUid, key: target.key)),
      );
    },
  );
}

/// One row per music folder (the top when there are several); [target] makes
/// it a list the scroller can bring a row of into view.
Widget rootsSliver(
  BuildContext context,
  WidgetRef ref,
  List<FolderRoot> roots,
  FolderNavigator open, {
  KFastScrollTargetController? target,
}) {
  final l10n = AppLocalizations.of(context);
  final mobile = FormFactor.of(context) == FormFactor.mobile;
  return folderRowsSliver(
    context,
    target: target,
    count: roots.length,
    builder: (context, i) {
      final root = roots[i];
      return switch (root.source) {
        CloudFolderRoot cloud => _CloudRootTile(
          root: root,
          cloud: cloud,
          mobile: mobile,
          open: open,
        ),
        LocalFolderRoot(:final local) => FolderTile(
          title: root.node.name,
          dimLine: folderLocationLabel(l10n, local, mobile: mobile),
          countLine: folderCounts(l10n, root.node),
          leading: RootIcon(volume: local.volume),
          onPlay: () => playFolder(
            ref,
            context,
            folder: root.source,
            key: root.node.key,
            name: root.node.name,
          ),
          playEnabled: root.node.deepSongs > 0,
          onMenu: ({bool viaKeyboard = false}) => openFolderMenu(
            context,
            folder: root.source,
            key: root.node.key,
            name: root.node.name,
            subfolders: root.node.subfolders,
            viaKeyboard: viaKeyboard,
          ),
          onTap: () => open(
            FolderLocation(
              sourceUid: root.source.sourceUid,
              key: root.node.key,
            ),
          ),
        ),
      };
    },
  );
}

class _CloudRootTile extends ConsumerWidget {
  const _CloudRootTile({
    required this.root,
    required this.cloud,
    required this.mobile,
    required this.open,
  });

  final FolderRoot root;
  final CloudFolderRoot cloud;
  final bool mobile;
  final FolderNavigator open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final displayState = ref.watch(
      cloudStatusProvider(cloud.sourceUid)
          .select((async) => cloudRootState(async.value)),
    );
    final state = cloudRootLineFor(
      l10n,
      displayState,
      folderCounts(l10n, root.node),
    );
    return FolderTile(
      title: root.node.name,
      dimLine: cloudRootLocationLabel(cloud, mobile: mobile),
      countLine: state.line,
      dimmed: state.dimmed,
      leading: const RootIcon.cloud(),
      onPlay: () => playFolder(
        ref,
        context,
        folder: root.source,
        key: root.node.key,
        name: root.node.name,
      ),
      playEnabled: root.node.deepSongs > 0,
      onMenu: ({bool viaKeyboard = false}) => openFolderMenu(
        context,
        folder: root.source,
        key: root.node.key,
        name: root.node.name,
        subfolders: root.node.subfolders,
        viaKeyboard: viaKeyboard,
      ),
      onTap: () =>
          open(FolderLocation(sourceUid: cloud.sourceUid, key: root.node.key)),
    );
  }
}

/// One row per folder with songs of its own (the flat view): name, the
/// folders above it, its song count.
Widget flatFoldersSliver(
  BuildContext context,
  WidgetRef ref,
  List<FlatFolder> folders,
  FolderNavigator open, {
  KFastScrollTargetController? target,
}) {
  final l10n = AppLocalizations.of(context);
  final mobile = FormFactor.of(context) == FormFactor.mobile;
  return folderRowsSliver(
    context,
    target: target,
    count: folders.length,
    builder: (context, i) {
      final folder = folders[i];
      return FolderTile(
        title: folder.node.key.isEmpty ? folder.root.node.name : folder.name,
        dimLine: _ancestorsLine(folder.ancestors, mobile: mobile),
        countLine: l10n.librarySongCount(folder.songCount),
        coverKey: folder.node.directCoverKey,
        seed: folder.node.key,
        onPlay: () => playFolder(
          ref,
          context,
          folder: folder.root.source,
          key: folder.node.key,
          name: folder.node.key.isEmpty ? folder.root.node.name : folder.name,
          flat: true,
        ),
        onMenu: ({bool viaKeyboard = false}) => openFolderMenu(
          context,
          folder: folder.root.source,
          key: folder.node.key,
          name: folder.node.key.isEmpty ? folder.root.node.name : folder.name,
          subfolders: 0,
          flat: true,
          viaKeyboard: viaKeyboard,
        ),
        onTap: () => open(
          FolderLocation(
            sourceUid: folder.root.source.sourceUid,
            key: folder.node.key,
            flat: true,
          ),
        ),
      );
    },
  );
}

/// `Music › Lossless › A`; the mobile shell keeps the first level and the two
/// nearest (`Music › … › Lossless › A`).
String _ancestorsLine(List<String> ancestors, {required bool mobile}) {
  if (mobile && ancestors.length > 3) {
    return [
      ancestors.first,
      '…',
      ...ancestors.sublist(ancestors.length - 2),
    ].join(' › ');
  }
  return ancestors.join(' › ');
}

/// Heading over the songs of a level, with the number of songs shown.
class FolderSongsHeader extends ConsumerWidget {
  const FolderSongsHeader({
    super.key,
    required this.scope,
    required this.sort,
    required this.filter,
    required this.direct,
    this.pathLine,
  });

  final SongScope scope;
  final SortOrder sort;
  final String filter;

  /// A level of the flat view: the title says subfolders are not included.
  final bool direct;

  /// Full path of the folder, shown dim above the title.
  final String? pathLine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final count = ref
        .watch(songIdsProvider((scope: scope, sort: sort, filter: filter)))
        .value
        ?.length;
    if (count == 0 && pathLine == null) return const SizedBox.shrink();
    final title = count == null
        ? ''
        : direct
        ? l10n.libraryFlatSongsHeader(count)
        : l10n.libraryFolderSongsHeader(count);
    final gutter = libraryBarGutter(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, KSpace.x3, gutter, KSpace.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pathLine != null)
            Text(
              pathLine!,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          if (count != 0)
            Text(title, style: Theme.of(context).textTheme.titleSmall),
        ],
      ),
    );
  }
}

/// Empty filter state for a folder level, root list or flat list.
class FolderNoMatch extends StatelessWidget {
  const FolderNoMatch({super.key, required this.message, this.onSearchAll});

  final String message;

  /// Offered on a level or roots list to jump to the flat list keeping the
  /// filter; null in the flat list itself.
  final VoidCallback? onSearchAll;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final search = onSearchAll;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: KSpace.x6,
          horizontal: KSpace.x4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            if (search != null) ...[
              const SizedBox(height: KSpace.x2),
              TextButton.icon(
                onPressed: search,
                icon: const Icon(KIcons.search, size: KIconSize.sm),
                label: Text(l10n.libraryFolderSearchAll),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
