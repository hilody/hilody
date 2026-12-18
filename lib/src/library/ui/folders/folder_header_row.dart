import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'folder_breadcrumb.dart';
import 'folder_header_model.dart';
import 'folder_place.dart';
import 'folder_slivers.dart';
import 'folder_tile.dart';

/// The two-line header over the bar of the mobile Folders tab: the open
/// folder and the folders above it. A tap goes one real level up through
/// [openUp] (which tints the folder left); a long press opens "Go to folder",
/// whose rows go through [openUp] too. Nothing for the flat list or when there
/// is no music folder.
class FolderHeaderRow extends ConsumerWidget {
  const FolderHeaderRow({
    super.key,
    required this.placeKey,
    required this.openUp,
  });

  final FolderPlaceKey placeKey;
  final FolderNavigator openUp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(folderPlaceProvider(placeKey)).value;
    if (place == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final model = folderHeaderModel(
      place,
      allFolders: l10n.libraryFoldersAll,
      locationOf: (f) => folderLocationLabel(l10n, f, mobile: true),
    );
    if (model == null) return const SizedBox.shrink();
    final up = model.up;
    final spoken = model.spokenParents;
    final segments = model.canJump
        ? folderSegments(l10n, place, mobile: true, jump: openUp)
        : const <KBreadcrumbSegment>[];
    // Offered whenever there is a level to show (including a single music
    // folder at its root, which lists that folder selected). "All folders"
    // has `model.canJump == false` so `segments` is empty.
    final canJump = segments.isNotEmpty;
    return KFolderHeader(
      title: model.title,
      parentPath: model.parentPath,
      kind: model.kind,
      onUp: up == null ? null : () => openUp(up),
      onJump: canJump ? () => showGoToFolder(context, all: segments) : null,
      semanticLabel: spoken == null
          ? null
          : l10n.libraryFolderHeaderLabel(model.title, spoken),
      upHint: l10n.libraryFolderHeaderUpHint,
      jumpLabel: l10n.libraryGoToFolder,
    );
  }
}
