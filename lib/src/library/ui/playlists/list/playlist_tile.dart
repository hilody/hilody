import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../domain/playlists/playlist_models.dart';
import '../../menus/more_button.dart';
import '../../playlist_common/playlist_cover.dart';
import '../menu/playlist_menu_rows.dart';
import 'playlist_card.dart';
import 'playlist_play.dart';

/// Playlist row: cover, name, counts, description (desktop: the edit date
/// when there is none). ▶ plays the playlist in its saved order and is off
/// for an empty one; ⋮ and long press open the menu.
class PlaylistTile extends ConsumerWidget {
  const PlaylistTile({
    super.key,
    required this.playlist,
    this.subtitle,
    this.showPlay = true,
    this.detailLine,
    this.detailAction,
    this.dimmed = false,
  });

  final PlaylistSummary playlist;

  /// Second line in place of the counts.
  final String? subtitle;

  /// False leaves the ▶ out.
  final bool showPlay;

  /// Third line in place of the usual one.
  final String? detailLine;

  /// A button before the ⋮.
  final Widget? detailAction;

  /// Dims the row, which still answers a tap.
  final bool dimmed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final line3 = playlist.description.isNotEmpty
        ? playlist.description
        : desktop
        ? l10n.playlistEditedOn(
            playlistMenuDate(
              l10n,
              DateTime.fromMillisecondsSinceEpoch(playlist.updatedAt),
            ),
          )
        : null;
    return KContextRegion(
      onOpen: (at) =>
          openPlaylistListMenu(context, playlist, viaKeyboard: at == null),
      child: KMediaCard(
        dimmed: dimmed,
        title: playlist.name,
        line2: subtitle ?? playlistStatsLine(l10n, playlist),
        line3: detailLine ?? line3,
        leading: PlaylistCover(
          uid: playlist.uid,
          autoCovers: playlist.autoCovers,
          dimension: KMediaCard.coverSize,
          radius: KMediaCard.coverRadius,
        ),
        onAction: showPlay ? () => playPlaylist(ref, context, playlist) : null,
        actionEnabled: playlist.trackCount > 0,
        actionLabel: l10n.plScreensPlay,
        trailing: withRowAction(
          detailAction,
          LibraryMoreButton(
            onPressed: ({required viaKeyboard}) => openPlaylistListMenu(
              context,
              playlist,
              viaKeyboard: viaKeyboard,
            ),
          ),
        ),
        onTap: () => openPlaylistPage(context, playlist),
      ),
    );
  }
}
