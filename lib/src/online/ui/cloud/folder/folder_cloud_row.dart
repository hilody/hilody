import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/cloud/browse/browse_result.dart';
import '../../../../library/domain/cloud/library_folder_cover.dart';
import '../../../../library/state/cloud/browse/folder_browse_controller.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/menus/more_button.dart';

/// Computes the live [LibraryFolderCover] for [entry] from [liveKeys].
///
/// Falls back to [entry.cover] before [liveKeys] loads. Uses the walked
/// [trailIds] (never path splitting on opaque folder ids) and retains a live
/// ancestor cover recorded on [entry.cover] so live adds/removals reflect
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
/// Returns "Trống" / "Empty" only when both [CloudFolder.folderCount] and
/// [CloudFolder.fileCount] are known zero. Partial counts display only known
/// positive counts and omit the line when the known side is zero while the
/// other side is unknown.
///
/// [songs] counts the files as songs, for a source that describes its folders.
String? folderCountText(
  AppLocalizations l10n,
  CloudFolder folder, {
  bool songs = false,
}) {
  final folders = folder.folderCount;
  final files = folder.fileCount;
  if (folders == null && files == null) return null;
  if (folders == 0 && files == 0) return l10n.cloudFolderCountEmpty;
  final parts = <String>[
    if (folders != null && folders > 0) l10n.libraryFolderCount(folders),
    if (files != null && files > 0)
      songs ? l10n.librarySongCount(files) : l10n.cloudFolderFileCount(files),
  ];
  if (parts.isEmpty) return null;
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
/// A file with a row in `tracks` carries its title, artist and duration, read
/// tags or not; any other file carries what its listing says, else the file
/// name stem.
CloudSongItem cloudSongForBrowsedFile(BrowsedFile file) {
  if (file.item.serverTags != null) return file.item;
  final artist = file.artist?.trim();
  return CloudSongItem(
    accountUid: file.item.accountUid,
    locator: file.item.locator,
    relPath: file.item.relPath,
    revision: file.item.revision,
    sizeBytes: file.item.sizeBytes,
    listedTitle: file.item.listedTitle,
    listedArtist: file.item.listedArtist,
    listedDuration: file.item.listedDuration,
    // A row with its own cover keeps it: the source's picture is cached by file
    // and would hide a cover that changes.
    listedCover: file.item.listedCover && file.coverKey == null,
    serverTags: CloudSongTags(
      title: file.title,
      artists: artist != null && artist.isNotEmpty ? [artist] : const [],
      durationMs: file.durationMs,
    ),
  );
}

/// How a source describes one of its folders (`CloudSourceEntry.folderRow`).
typedef FolderLook = ({IconData icon, String title, String detail});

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
    this.look,
    this.showLibraryLine = true,
  });

  final CloudFolder folder;
  final LibraryFolderCover cover;
  final List<FolderTrailEntry> trail;
  final VoidCallback onTap;
  final void Function({required bool viaKeyboard}) onMenu;

  /// Optional line 2 text (e.g. parent path in search results), replacing the
  /// child count line.
  final String? subtitleOverride;

  /// The source's own icon, name and line 2; the counts then take line 3 and
  /// [subtitleOverride] is not shown.
  final FolderLook? look;

  /// False = every folder here is in the Library, so [look] does not say so.
  final bool showLibraryLine;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final look = this.look;
    final secondary =
        look?.detail ?? subtitleOverride ?? folderCountText(l10n, folder);
    final libraryLine = folderLibraryText(l10n, cover, trail);
    final String? line2;
    final String? line3;
    if (look != null) {
      final rest = [
        ?folderCountText(l10n, folder, songs: true),
        if (showLibraryLine) ?libraryLine,
      ].join(' · ');
      line2 = secondary;
      line3 = rest.isEmpty ? null : rest;
    } else if (secondary != null && secondary.isNotEmpty) {
      line2 = secondary;
      line3 = libraryLine;
    } else {
      line2 = libraryLine;
      line3 = null;
    }
    return KContextRegion(
      onOpen: (at) => onMenu(viaKeyboard: at == null),
      child: KMediaCard(
        title: look?.title ?? folder.name,
        line2: line2,
        line3: line3,
        leading: _FolderLeadingTile(icon: look?.icon ?? KIcons.folders),
        trailing: LibraryMoreButton(onPressed: onMenu),
        onTap: onTap,
      ),
    );
  }
}

class _FolderLeadingTile extends StatelessWidget {
  const _FolderLeadingTile({required this.icon});

  final IconData icon;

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
          child: Icon(icon, color: scheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
