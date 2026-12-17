import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../library/domain/cloud/library_folder_cover.dart';
import '../../../../library/state/cloud/browse/folder_browse_controller.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/menus/more_button.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/cloud_folder.dart';

/// Computes the live [LibraryFolderCover] for [entry] from [liveKeys].
///
/// Falls back to [entry.cover] before [liveKeys] loads. When [trailIds] is
/// empty (such as in search results), checks previously recorded ancestor cover
/// keys and path prefixes against [liveKeys] so live adds/removals reflect
/// immediately without extra network requests.
LibraryFolderCover resolveFolderCover(
  BrowsedFolder entry,
  Set<String>? liveKeys,
  Iterable<String> trailIds,
) {
  if (liveKeys == null) return entry.cover;
  final direct = coverOf(liveKeys, entry.folder.id, trailIds);
  if (direct is! NoCover) return direct;
  final existing = entry.cover;
  if (existing is InLibraryVia && liveKeys.contains(existing.key)) {
    return existing;
  }
  final id = entry.folder.id;
  if (id.contains('/')) {
    final parts = id.split('/');
    for (var i = 1; i < parts.length; i++) {
      final prefix = parts.sublist(0, i).join('/');
      if (liveKeys.contains(prefix)) return InLibraryVia(prefix);
    }
  }
  return NoCover();
}

/// Resolves the display name of an ancestor folder [key] using the walked
/// [trail], falling back to the last path segment of [key].
String folderAncestorName(String key, List<FolderTrailEntry> trail) {
  for (final entry in trail) {
    if (entry.id == key) return entry.name;
  }
  final segments = key.split('/').where((s) => s.isNotEmpty);
  return segments.lastOrNull ?? key;
}

/// Formats child counts for [folder] only when the server supplied them.
///
/// Returns null when both [CloudFolder.folderCount] and
/// [CloudFolder.fileCount] are null so servers without count metadata never
/// render a placeholder count line.
String? folderCountText(AppLocalizations l10n, CloudFolder folder) {
  final folders = folder.folderCount;
  final files = folder.fileCount;
  if (folders == null && files == null) return null;
  final folderCount = folders ?? 0;
  final fileCount = files ?? 0;
  if (folderCount == 0 && fileCount == 0) return l10n.cloudFolderCountEmpty;
  final parts = <String>[
    if (folderCount > 0) l10n.libraryFolderCount(folderCount),
    if (fileCount > 0) l10n.cloudFolderFileCount(fileCount),
  ];
  return parts.join(' · ');
}

/// Formats the grey library-membership status line for [cover], or null when
/// the folder is not in the library.
String? folderLibraryText(
  AppLocalizations l10n,
  LibraryFolderCover cover,
  List<FolderTrailEntry> trail,
) => switch (cover) {
  NoCover() => null,
  InLibrary() => l10n.cloudIncluded,
  InLibraryVia(key: '') => l10n.cloudAll,
  InLibraryVia(:final key) => l10n.cloudVia(folderAncestorName(key, trail)),
};

/// Adapts a [BrowsedFile] to a [CloudSongItem] for display in `CloudSongRow`
/// and `openCloudSongMenu`.
///
/// Tagged files carry their scanned title, artist, and duration; untagged files
/// carry only the file name stem with null artist ("Unknown artist") and no
/// duration.
CloudSongItem cloudSongForBrowsedFile(BrowsedFile file) {
  if (file.item.serverTags != null) return file.item;
  final artist = file.hasReadTags ? file.artist?.trim() : null;
  return CloudSongItem(
    accountUid: file.item.accountUid,
    locator: file.item.locator,
    relPath: file.item.relPath,
    revision: file.item.revision,
    sizeBytes: file.item.sizeBytes,
    serverTags: CloudSongTags(
      title: file.title,
      artists: artist != null && artist.isNotEmpty ? [artist] : const [],
      durationMs: file.hasReadTags ? file.durationMs : null,
    ),
  );
}

/// Non-interactive root row shown under the search bar when viewing the
/// account's root directory on both mobile and desktop shells.
class FolderRootRow extends StatelessWidget {
  const FolderRootRow({super.key, required this.accountName});

  final String accountName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final gutter = libraryGutter(context);
    return Semantics(
      header: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: KLayout.minTargetDesktop,
          ),
          child: Row(
            children: [
              Icon(
                KIcons.folders,
                size: KIconSize.sm,
                color: scheme.onSurfaceVariant,
              ),
              const KGap(KSpace.x3),
              Expanded(
                child: Text(
                  accountName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyLarge?.copyWith(color: scheme.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One folder row inside a folder-tree cloud browser or its search results.
///
/// Renders a 56 dp `secondaryContainer` folder tile, optional child count line
/// (only when provided by the server), optional grey library status line (moved
/// up under the name when no count line exists), and a ⋮ menu button (with
/// desktop right-click / long-press opening the same menu).
class FolderCloudRow extends StatelessWidget {
  const FolderCloudRow({
    super.key,
    required this.folder,
    required this.cover,
    required this.trail,
    required this.onTap,
    required this.onMenu,
    this.subtitleOverride,
    this.revealStrength,
  });

  final CloudFolder folder;
  final LibraryFolderCover cover;
  final List<FolderTrailEntry> trail;
  final VoidCallback onTap;
  final void Function({required bool viaKeyboard}) onMenu;

  /// Optional line 2 text (e.g. parent path in search results), replacing the
  /// child count line.
  final String? subtitleOverride;

  /// Optional reveal highlight strength (1 -> 0) after stepping up from this
  /// folder.
  final Animation<double>? revealStrength;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final secondary = subtitleOverride ?? folderCountText(l10n, folder);
    final libraryLine = folderLibraryText(l10n, cover, trail);
    final String? line2;
    final String? line3;
    if (secondary != null && secondary.isNotEmpty) {
      line2 = secondary;
      line3 = libraryLine;
    } else {
      line2 = libraryLine;
      line3 = null;
    }
    Widget card = KMediaCard(
      title: folder.name,
      line2: line2,
      line3: line3,
      leading: const _FolderLeadingTile(),
      trailing: LibraryMoreButton(onPressed: onMenu),
      onTap: onTap,
    );
    final reveal = revealStrength;
    if (reveal != null) {
      final scheme = Theme.of(context).colorScheme;
      final mobile = FormFactor.of(context) == FormFactor.mobile;
      card = AnimatedBuilder(
        animation: reveal,
        builder: (context, child) {
          final alpha = reveal.value;
          if (alpha <= 0) return child!;
          return DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              color: scheme.secondaryContainer.withValues(alpha: alpha * 0.45),
              borderRadius: mobile ? BorderRadius.zero : KRadius.md,
            ),
            child: child,
          );
        },
        child: card,
      );
    }
    return KContextRegion(
      onOpen: (at) => onMenu(viaKeyboard: at == null),
      child: card,
    );
  }
}

class _FolderLeadingTile extends StatelessWidget {
  const _FolderLeadingTile();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: KMediaCard.coverRadius,
        ),
        child: SizedBox.square(
          dimension: KMediaCard.coverSize,
          child: Icon(KIcons.folders, color: scheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
