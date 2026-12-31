import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KSheetToastHost, showAppSnackBarOn;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/playlists/playlist_ids.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../state/playlists/playlist_providers.dart';

final _log = Logger('library.favorites');

/// Adds [tracks] to Favorites in one transaction, the same write every
/// "Add all to favorites" row uses.
Future<AddToPlaylistsResult> addTracksToFavorites(
  ProviderContainer container,
  List<TrackId> tracks,
) => container
    .read(playlistStoreProvider)
    .addToPlaylists(
      tracks: tracks,
      playlistUids: const [PlaylistUids.favorites],
    );

/// What a menu does to add: gets the container and the root context (for
/// toasts of its own, read before any await) and returns the write's result.
typedef FavoriteAdd = Future<AddToPlaylistsResult?> Function(
  ProviderContainer container,
  BuildContext root,
);

/// Runs [add] and says how it went: "Added N, M already there", "not found"
/// when the source is gone, or one failure text. [add] returns null when it
/// already said why nothing was added (a missing or empty source).
///
/// The container, the words and the root messenger are taken before the first
/// await, so the toast outlives the menu that started it.
Future<void> addAllToFavoritesAndSay(
  BuildContext context,
  FavoriteAdd add,
) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final root = Navigator.of(context, rootNavigator: true).context;
  final messenger = ScaffoldMessenger.of(root);
  void say(String message) {
    if (context.mounted) {
      KSheetToastHost.show(context, message);
    } else if (messenger.mounted) {
      showAppSnackBarOn(messenger, message);
    }
  }

  try {
    final result = await add(container, root);
    if (result == null) return;
    say(
      result.goneUids.isNotEmpty
          ? l10n.libraryNotFoundMessage
          : l10n.playlistFavoritedAll(
              result.addedTrackCount,
              result.skippedTrackCount,
            ),
    );
  } on Object catch (e, s) {
    _log.warning('Adding to Favorites failed', e, s);
    say(l10n.libraryFavoriteFailed);
  }
}
