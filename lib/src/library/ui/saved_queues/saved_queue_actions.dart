import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/state/playback_providers.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../state/saved_queues/saved_queue_providers.dart';
import '../add_to_playlist/add_to_playlist.dart';
import '../menus/favorite_all.dart';
import 'saved_queue_read.dart';

final _log = Logger('library.saved_queues');

/// The songs of saved queue [uid] that can play now, read at the moment of the
/// call. Null after saying why on [root]: the queue is gone, or has nothing
/// playable.
Future<List<TrackId>?> _playableOrSay(
  BuildContext root,
  AppLocalizations l10n,
  ProviderContainer container,
  String uid,
) async {
  final detail = await readSavedQueue(
    container.read(savedQueueStoreProvider),
    uid,
  );
  if (!root.mounted) return null;
  if (detail == null) {
    showAppSnackBar(root, l10n.savedQueueNotFoundTitle);
    return null;
  }
  final ids = detail.playableIds;
  if (ids.isEmpty) {
    showAppSnackBar(root, l10n.libraryNothingToPlay);
    return null;
  }
  return ids;
}

/// Runs [body] for saved queue [uid] with the root context, the container and
/// the words taken before any await; a failure is logged and shown as
/// [failure].
Future<void> _guarded(
  BuildContext context,
  String what,
  String Function(AppLocalizations l10n) failure,
  Future<void> Function(
    BuildContext root,
    AppLocalizations l10n,
    ProviderContainer container,
  )
  body,
) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final root = Navigator.of(context, rootNavigator: true).context;
  try {
    await body(root, l10n, container);
  } on Object catch (e, s) {
    _log.warning('$what failed', e, s);
    if (root.mounted) showAppSnackBar(root, failure(l10n));
  }
}

/// Adds the songs of saved queue [uid] to the end of the current queue.
Future<void> appendSavedQueue(BuildContext context, String uid) => _guarded(
  context,
  'adding saved queue $uid to the queue',
  (l10n) => l10n.libraryMenuQueueFailed,
  (root, l10n, container) async {
    final commands = container.read(playbackCommandsProvider);
    final ids = await _playableOrSay(root, l10n, container, uid);
    if (ids == null) return;
    await commands.enqueue(ids);
    if (root.mounted) showAppSnackBar(root, l10n.libraryMenuQueued);
  },
);

/// Opens the "add to playlist" picker with the songs of saved queue [uid];
/// [sourceLabel] names the queue in it. Resolves to `true` when the user
/// confirmed adding to at least one playlist.
Future<bool> saveSavedQueueAsPlaylist(
  BuildContext context,
  String uid,
  String sourceLabel, {
  bool stacked = false,
}) async {
  var added = false;
  await _guarded(
    context,
    'saving saved queue $uid as a playlist',
    (l10n) => l10n.playlistAddFailed,
    (root, l10n, container) async {
      final ids = await _playableOrSay(root, l10n, container, uid);
      if (ids == null || !root.mounted) return;
      added = await showAddToPlaylist(
        root,
        AddToPlaylistRequest(tracks: ids, sourceLabel: sourceLabel),
        stacked: stacked,
      );
    },
  );
  return added;
}

/// Adds the songs of saved queue [uid] to Favorites for
/// `addAllToFavoritesAndSay`; null after saying why on [root] when the queue
/// is gone or has nothing playable.
Future<AddToPlaylistsResult?> favoriteSavedQueue(
  ProviderContainer container,
  BuildContext root,
  String uid,
) async {
  final ids = await _playableOrSay(
    root,
    AppLocalizations.of(root),
    container,
    uid,
  );
  if (ids == null) return null;
  return addTracksToFavorites(container, ids);
}

/// Removes the entries of saved queue [uid] whose song is missing now (read at
/// the moment of the call, not from the count the menu drew) and says how
/// many went. Nothing to remove stays quiet.
Future<void> removeMissingFromSavedQueue(BuildContext context, String uid) =>
    _guarded(
      context,
      'removing the missing songs of saved queue $uid',
      (l10n) => l10n.savedQueueRemoveFailed,
      (root, l10n, container) async {
        final removed = await container
            .read(savedQueueStoreProvider)
            .removeMissingFromSavedQueue(uid);
        if (removed > 0 && root.mounted) {
          showAppSnackBar(root, l10n.savedQueueRemovedMissing(removed));
        }
      },
    );
