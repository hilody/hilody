import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/track_info.dart';
import '../../../domain/playlists/playlist_ids.dart';
import '../../../domain/playlists/playlist_models.dart';
import '../../../state/playlists/playlist_page_controller.dart';
import '../../membership/favorite_flows.dart';
import '../playlist_removal_toasts.dart';

final _log = Logger('library.playlists');

/// Removes every missing entry of playlist [uid] through its open page, with
/// an Undo toast.
Future<void> removeUnavailableOnPage(BuildContext context, String uid) =>
    _removeOnPage(
      context,
      (page) => page(uid).removeUnavailable(),
      (l10n, removal) =>
          l10n.playlistRemovedUnavailable(removal.entryUids.length),
    );

/// How a removal through the open page ended.
enum PageRemoval {
  /// Written; the Undo toast is up.
  removed,

  /// Nothing to remove (the entry was already gone).
  nothing,

  /// The write failed (the toast said so).
  failed,

  /// Dropped silently behind an earlier failed write.
  cancelled,
}

/// Removes one entry of playlist [uid] through its open page, with an Undo
/// toast. The one path of every single-entry removal.
///
/// On the Favorites page, an online song in the library asks first (optionally
/// removing it from the library too); Cancel returns [PageRemoval.nothing] so
/// the row stays and edit-mode focus returns to it.
Future<PageRemoval> removeEntryOnPage(
  BuildContext context,
  String uid,
  PlaylistEntryView entry, {
  int Function()? now,
}) {
  if (uid == PlaylistUids.favorites &&
      entry.info.status == TrackAvailability.remote) {
    return _removeRemoteFavoriteOnPage(context, entry, now: now);
  }
  return _removeOnPage(
    context,
    (page) => page(uid).remove([entry.uid]),
    (l10n, _) => uid == PlaylistUids.favorites
        ? l10n.playlistRemovedFavorite(entry.info.title)
        : l10n.playlistRemovedEntry(entry.info.title),
  );
}

Future<PageRemoval> _removeRemoteFavoriteOnPage(
  BuildContext context,
  PlaylistEntryView entry, {
  int Function()? now,
}) async {
  final container = ProviderScope.containerOf(context);
  final l10n = AppLocalizations.of(context);
  final root = Navigator.of(context, rootNavigator: true).context;
  final outcome = await confirmAndRemoveRemoteFavorite(
    context,
    entry.info.id,
    title: entry.info.title,
    now: now,
    container: container,
  );
  return switch (outcome) {
    RemoteUnfavoriteOutcome.cancelled => PageRemoval.nothing,
    RemoteUnfavoriteOutcome.failed => PageRemoval.failed,
    RemoteUnfavoriteOutcome.removedFromLibrary => PageRemoval.removed,
    RemoteUnfavoriteOutcome.keepInLibrary =>
      root.mounted
          ? _removeOnPageCaptured(
              container,
              l10n,
              root,
              (page) => page(PlaylistUids.favorites).remove([entry.uid]),
              (l10n, _) => l10n.playlistRemovedFavorite(entry.info.title),
            )
          : PageRemoval.nothing,
  };
}

typedef _PageOf = PlaylistPageController Function(String uid);

/// Runs [remove] on the page's controller and announces the result. A write
/// that failed says so once; the writes queued behind it were cancelled and
/// stay silent. Everything the toast needs is taken before the write, as the
/// row may be gone when it ends.
Future<PageRemoval> _removeOnPage(
  BuildContext context,
  Future<PlaylistRemoval?> Function(_PageOf page) remove,
  String Function(AppLocalizations l10n, PlaylistRemoval removal) message,
) => _removeOnPageCaptured(
  ProviderScope.containerOf(context),
  AppLocalizations.of(context),
  Navigator.of(context, rootNavigator: true).context,
  remove,
  message,
);

Future<PageRemoval> _removeOnPageCaptured(
  ProviderContainer container,
  AppLocalizations l10n,
  BuildContext root,
  Future<PlaylistRemoval?> Function(_PageOf page) remove,
  String Function(AppLocalizations l10n, PlaylistRemoval removal) message,
) async {
  try {
    final removal = await remove(
      (uid) => container.read(playlistPageProvider(uid).notifier),
    );
    if (removal == null) return PageRemoval.nothing;
    if (root.mounted) {
      showRemovalToast(root, container, removal, message(l10n, removal));
    }
    return PageRemoval.removed;
  } on PlaylistWriteFailure catch (failure) {
    if (failure.cancelled) return PageRemoval.cancelled;
    _log.warning('A playlist removal failed', failure.cause);
    if (root.mounted) showAppSnackBar(root, l10n.playlistSaveFailed);
  } on Object catch (error, stack) {
    _log.warning('A playlist removal failed', error, stack);
    if (root.mounted) showAppSnackBar(root, l10n.playlistSaveFailed);
  }
  return PageRemoval.failed;
}
