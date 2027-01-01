import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/playlists/playlist_models.dart';
import '../../../library/ui/add_to_playlist/add_to_playlist.dart';
import '../../../library/ui/info/song_info_web_actions.dart'
    show copySongInfoLink, openSongInfoLink;
import '../../../library/ui/membership/favorite_flows.dart';
import '../../../library/ui/membership/remove_from_library_flow.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../media/domain/track_id.dart';
import '../../../platform/state/link_opener_provider.dart';
// reuse-ok: ui-no-data: only the type RunCancel, passed in by the caller
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/source_scripts.dart';
import '../../state/actions/online_radio.dart';
import '../../state/actions/online_queue_actions.dart';
import '../../state/online_browse_providers.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_play.dart' show OnlinePlayResult;
import '../search/online_locations.dart';

export 'online_page_cancel.dart';

final _log = Logger('online.menu');

/// The actions behind the rows of the online menus. Each takes what it needs
/// from the [container] when it runs, so a menu chosen after its page went
/// away still works. Failures are logged (the type only: a message may hold
/// a link) and shown as a toast.
class OnlineMenuActions {
  OnlineMenuActions(this.container, this.installId);

  final ProviderContainer container;
  final String installId;

  /// Adds [card] to Favorites or takes it out through the library flows.
  Future<void> setFavorite(
    BuildContext context,
    OnlineCard card, {
    required bool on,
  }) async {
    final l10n = AppLocalizations.of(context);
    final root =
        Navigator.maybeOf(context, rootNavigator: true)?.context ?? context;
    final messenger = ScaffoldMessenger.maybeOf(root);
    void say(String text) {
      // Over the menu while it stays open, else on the page.
      if (context.mounted) {
        KSheetToastHost.show(context, text);
      } else if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, text);
      }
    }

    final writer = container.read(onlineTrackWriterProvider);
    final List<TrackId> ids;
    try {
      if (on) {
        final added = await writer.favorite(installId, card);
        say(
          added
              ? l10n.libraryFavoriteAddedWithLibrary
              : l10n.onlineFavoriteAdded,
        );
        return;
      }
      ids = await writer.upsertCards(installId, [card]);
    } on Object catch (e) {
      _log.warning('favourite failed: ${e.runtimeType}');
      say(l10n.libraryFavoriteFailed);
      return;
    }
    if (!context.mounted) return;
    await unfavoriteAndSay(
      context,
      ids,
      singleTitle: card.title,
      container: container,
    );
  }

  /// Adds [card] to the library and announces it when newly added.
  Future<void> addToLibrary(BuildContext context, OnlineCard card) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final result = await container
          .read(onlineTrackWriterProvider)
          .addToLibrary(installId, [card]);
      if (result.added > 0 && messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l10n.libraryAddedToLibrary);
      }
    } on Object catch (e) {
      _log.warning('add to library failed: ${e.runtimeType}');
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l10n.libraryAddToLibraryFailed);
      }
    }
  }

  /// Confirms and removes [card] from the library through the library flow.
  Future<void> removeFromLibrary(BuildContext context, OnlineCard card) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final List<TrackId> ids;
    try {
      ids = await container.read(onlineTrackWriterProvider).upsertCards(
        installId,
        [card],
      );
    } on Object catch (e) {
      _log.warning('remove from library failed: ${e.runtimeType}');
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l10n.libraryRemoveFailed);
      }
      return;
    }
    if (!context.mounted) return;
    await removeFromLibraryAndSay(context, ids, singleTitle: card.title);
  }

  /// Writes the row of [card], then opens the playlist picker for it. True
  /// closes the menu, also when the write failed: its toast is under the menu.
  Future<bool> addToPlaylist(
    BuildContext context,
    OnlineCard card, {
    bool stacked = false,
  }) async {
    final failed = AppLocalizations.of(context).playlistAddFailed;
    final List<TrackId> ids;
    try {
      ids = await container.read(onlineTrackWriterProvider).upsertCards(
        installId,
        [card],
      );
    } on Object catch (e) {
      _log.warning('playlist write failed: ${e.runtimeType}');
      if (context.mounted) showAppSnackBar(context, failed);
      return true;
    }
    if (!context.mounted) return false;
    return showAddToPlaylist(
      context,
      AddToPlaylistRequest(tracks: ids, sourceLabel: card.title),
      stacked: stacked,
    );
  }

  /// Writes the rows of [cards] (chunks of 200), then opens the playlist
  /// picker for them. Nothing is written before this is called. True closes
  /// the menu, as in [addToPlaylist].
  Future<bool> addCardsToPlaylist(
    BuildContext context,
    List<OnlineCard> cards,
    String label, {
    bool stacked = false,
  }) async {
    final l10n = AppLocalizations.of(context);
    final List<TrackId> ids;
    try {
      ids = await container
          .read(onlineQueueActionsProvider)
          .upsert(installId, cards);
    } on Object catch (e) {
      _log.warning('playlist write failed: ${e.runtimeType}');
      if (context.mounted) showAppSnackBar(context, l10n.playlistAddFailed);
      return true;
    }
    if (!context.mounted) return false;
    return showAddToPlaylist(
      context,
      AddToPlaylistRequest(tracks: ids, sourceLabel: label),
      stacked: stacked,
    );
  }

  /// Starts a radio from [seed] and says so when it did not work. [cancel]
  /// ends the `music.related` run with the page the menu was opened on.
  Future<void> radio(
    BuildContext context,
    OnlineCard seed,
    String sourceName, {
    required RunCancel cancel,
  }) async {
    final failed = AppLocalizations.of(context).libraryPlayFailed;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final scripts = container.read(onlineSourceScriptsProvider(installId));
    final OnlinePlayResult result;
    if (scripts is! SourceReady) {
      result = OnlinePlayResult.failed;
    } else {
      result = await container
          .read(onlineRadioProvider)
          .start(installId, scripts.scripts, seed, sourceName, cancel: cancel);
    }
    if ((result == OnlinePlayResult.failed ||
            result == OnlinePlayResult.refused) &&
        messenger != null &&
        messenger.mounted) {
      showAppSnackBarOn(messenger, failed);
    }
  }

  /// Opens the page of [artist] (an artist with a plugin id).
  Future<void> goArtist(BuildContext context, CardRef artist) async {
    final id = artist.id;
    if (id == null) return;
    unawaited(
      GoRouter.of(
        context,
      ).push<void>(OnlineLocations.artist(installId, id), extra: artist.name),
    );
  }

  /// Puts [url] on the clipboard and says so.
  Future<void> copyLink(BuildContext context, String url) =>
      copySongInfoLink(context, url);

  /// Hands [url] to the system browser; says so when it cannot.
  Future<void> openLink(BuildContext context, String url) =>
      openSongInfoLink(context, container.read(linkOpenerProvider), url);

  /// Writes the rows of [cards] (chunks of 200), then queues them through the
  /// menu runner: next in the queue, or at its end. Nothing is written before
  /// this is called.
  Future<void> queue(
    BuildContext context,
    MenuActionRunner runner,
    List<OnlineCard> cards, {
    required bool next,
  }) async {
    final l10n = AppLocalizations.of(context);
    final List<TrackId> ids;
    try {
      ids = await container
          .read(onlineQueueActionsProvider)
          .upsert(installId, cards);
    } on Object catch (e) {
      _log.warning('queue write failed: ${e.runtimeType}');
      if (context.mounted) {
        showAppSnackBar(context, l10n.libraryMenuQueueFailed);
      }
      return;
    }
    if (!context.mounted) return;
    await (next ? runner.playNext(ids) : runner.enqueue(ids));
  }
}
