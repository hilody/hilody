import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/membership/library_membership.dart';
import '../../../library/domain/playlists/playlist_models.dart';
import '../../../library/ui/add_to_playlist/add_to_playlist.dart';
import '../../../library/ui/info/song_info_web_actions.dart'
    show copySongInfoLink, openSongInfoLink;
import '../../../library/ui/membership/favorite_flows.dart';
import '../../../library/ui/membership/remove_from_library_flow.dart';
import '../../../library/state/membership/membership_providers.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../media/domain/track_id.dart';
import '../../../platform/state/link_opener_provider.dart';
// reuse-ok: ui-no-data: only the type RunCancel, passed in by the caller
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/match/play_result.dart';
import '../../state/actions/online_radio.dart';
import '../../state/actions/online_queue_actions.dart';
import '../../state/match/match_states.dart';
import '../../state/online_browse_providers.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_play.dart' show OnlinePlayResult;
import '../match/playable_ids.dart';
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
  /// False when nothing changed: it failed, or the user backed out.
  Future<bool> setFavorite(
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

    final List<TrackId> ids;
    try {
      if (isViewOnlySource(container, installId)) {
        final store = container.read(playMatchStoreProvider);
        final PlayKey key = (installId: installId, itemId: card.id);
        if (on) {
          final saved = await playableIdsOf(
            context,
            installId,
            card,
            container: container,
          );
          if (saved == null || !root.mounted) return false;
          // Already a favorite under another screen: Undo must not take it out.
          final liked = await store.watchFavorites(installId).first;
          final match = await store.matchedOf(key);
          final toast = l10n.onlineMatchFavoriteAdded(
            versionPlaceName(container, l10n, match?.targetInstall),
          );
          if (liked.contains(card.id)) {
            say(toast);
            return true;
          }
          if (!root.mounted) return false;
          return await favoriteAndSay(
            context.mounted ? context : root,
            saved,
            container: container,
            fallbackToast: toast,
            offerUndo: true,
          );
        }
        // Taking out never looks a version up.
        final match = await store.matchedOf(key);
        if (match == null) return true;
        ids = [match.track];
      } else {
        final writer = container.read(onlineTrackWriterProvider);
        if (on) {
          final added = await writer.favorite(installId, card);
          say(
            added
                ? l10n.libraryFavoriteAddedWithLibrary
                : l10n.onlineFavoriteAdded,
          );
          return true;
        }
        ids = await writer.upsertCards(installId, [card]);
      }
    } on Object catch (e) {
      _log.warning('favourite failed: ${e.runtimeType}');
      say(l10n.libraryFavoriteFailed);
      return false;
    }
    if (!root.mounted) return false;
    return unfavoriteAndSay(
      context.mounted ? context : root,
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
      final viewOnly = isViewOnlySource(container, installId);
      final RemoteAdd result;
      if (viewOnly) {
        final ids = await playableIdsOf(
          context,
          installId,
          card,
          container: container,
        );
        if (ids == null) return;
        result = await container
            .read(libraryMembershipProvider)
            .addRemote(ids, DateTime.now().millisecondsSinceEpoch);
      } else {
        result = await container.read(onlineTrackWriterProvider).addToLibrary(
          installId,
          [card],
        );
      }
      // The version may have been in the library already: say so all the same.
      if ((result.added > 0 || viewOnly) &&
          messenger != null &&
          messenger.mounted) {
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
      if (isViewOnlySource(container, installId)) {
        final match = await container.read(playMatchStoreProvider).matchedOf((
          installId: installId,
          itemId: card.id,
        ));
        if (match == null) return;
        ids = [match.track];
      } else {
        ids = await container.read(onlineTrackWriterProvider).upsertCards(
          installId,
          [card],
        );
      }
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
    final List<TrackId>? ids;
    try {
      ids = await playableIdsOf(context, installId, card, container: container);
    } on Object catch (e) {
      _log.warning('playlist write failed: ${e.runtimeType}');
      if (context.mounted) showAppSnackBar(context, failed);
      return true;
    }
    if (ids == null || !context.mounted) return false;
    return showAddToPlaylist(
      context,
      AddToPlaylistRequest(tracks: ids, sourceLabel: card.title),
      stacked: stacked,
    );
  }

  /// Looks the version of the view-only [card] up while the menu stays open;
  /// the step opens the playlist picker for it. Null when there is none.
  Future<Future<bool> Function(BuildContext context)?> loadForPlaylist(
    BuildContext context,
    OnlineCard card,
  ) async {
    final List<TrackId>? ids;
    try {
      ids = await playableIdsOf(
        context,
        installId,
        card,
        container: container,
        overMenu: true,
      );
    } on Object catch (e) {
      _log.warning('playlist lookup failed: ${e.runtimeType}');
      throw const KMenuLoadFailed();
    }
    final found = ids;
    if (found == null) return null;
    return (ctx) => showAddToPlaylist(
      ctx,
      AddToPlaylistRequest(tracks: found, sourceLabel: card.title),
      stacked: true,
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
    String? note;
    try {
      if (isViewOnlySource(container, installId)) {
        final matched = await matchAll(
          context,
          container,
          installId,
          cards,
          title: l10n.onlineAddToPlaylist,
          name: label,
        );
        if (matched == null || !context.mounted) return false;
        ids = matched.ids;
        note = matchedNote(l10n, matched);
        if (ids.isEmpty && note != null) {
          showAppSnackBar(context, note);
          return true;
        }
      } else {
        ids = await container
            .read(onlineQueueActionsProvider)
            .upsert(installId, cards);
      }
    } on Object catch (e) {
      _log.warning('playlist write failed: ${e.runtimeType}');
      if (context.mounted) showAppSnackBar(context, l10n.playlistAddFailed);
      return true;
    }
    if (!context.mounted) return false;
    return showAddToPlaylist(
      context,
      AddToPlaylistRequest(tracks: ids, sourceLabel: label, note: note),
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

  /// [queue] for the songs of an album, playlist or artist: a view-only
  /// source matches them all first, without asking about any one.
  Future<void> queueAll(
    BuildContext context,
    MenuActionRunner runner,
    List<OnlineCard> cards, {
    required bool next,
    required String name,
  }) async {
    if (!isViewOnlySource(container, installId)) {
      return queue(context, runner, cards, next: next);
    }
    final l10n = AppLocalizations.of(context);
    final matched = await matchAll(
      context,
      container,
      installId,
      cards,
      title: next ? l10n.libraryMenuPlayNext : l10n.onlineAddToQueue,
      name: name,
    );
    if (matched == null || !context.mounted) return;
    final note = matchedNote(l10n, matched);
    if (matched.ids.isEmpty) {
      if (note != null) showAppSnackBar(context, note);
      return;
    }
    await (next
        ? runner.playNext(matched.ids, note: note)
        : runner.enqueue(matched.ids, note: note));
  }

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
    final List<TrackId>? ids;
    try {
      // A view-only source queues one song at a time, as its version.
      ids = cards.length == 1 && isViewOnlySource(container, installId)
          ? await playableIdsOf(
              context,
              installId,
              cards.single,
              container: container,
            )
          : await container
                .read(onlineQueueActionsProvider)
                .upsert(installId, cards);
    } on Object catch (e) {
      _log.warning('queue write failed: ${e.runtimeType}');
      if (context.mounted) {
        showAppSnackBar(context, l10n.libraryMenuQueueFailed);
      }
      return;
    }
    if (ids == null || !context.mounted) return;
    await (next ? runner.playNext(ids) : runner.enqueue(ids));
  }
}
