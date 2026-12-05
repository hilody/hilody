import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/playlists/playlist_models.dart';
import '../../../library/ui/add_to_playlist/add_to_playlist.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_favorite.dart';
import '../../state/actions/online_queue_actions.dart';
import '../../state/online_data_providers.dart';
import '../search/online_locations.dart';

final _log = Logger('online.menu');

/// The actions behind the rows of the online menus. Each takes what it needs
/// from the [container] when it runs, so a menu chosen after its page went
/// away still works. Failures are logged (the type only: a message may hold
/// a link) and shown as a toast.
class OnlineMenuActions {
  OnlineMenuActions(this.container, this.installId);

  final ProviderContainer container;
  final String installId;

  /// Adds [card] to Favorites or takes it out, then says so.
  Future<void> setFavorite(
    BuildContext context,
    OnlineCard card, {
    required bool on,
  }) async {
    final l10n = AppLocalizations.of(context);
    try {
      await container
          .read(onlineFavoriteActionProvider)
          .set(installId, card, favorite: on);
    } on Object catch (e) {
      _log.warning('favourite failed: ${e.runtimeType}');
      if (context.mounted) showAppSnackBar(context, l10n.libraryFavoriteFailed);
      return;
    }
    if (context.mounted) {
      showAppSnackBar(
        context,
        on ? l10n.onlineFavoriteAdded : l10n.onlineFavoriteRemoved,
      );
    }
  }

  /// Writes the row of [card], then opens the playlist picker for it. A
  /// failed write throws: the menu runner logs it and shows its toast.
  Future<void> addToPlaylist(BuildContext context, OnlineCard card) async {
    final ids = await container.read(onlineTrackWriterProvider).upsertCards(
      installId,
      [card],
    );
    if (!context.mounted) return;
    await showAddToPlaylist(
      context,
      AddToPlaylistRequest(tracks: ids, sourceLabel: card.title),
    );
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
  Future<void> copyLink(BuildContext context, String url) async {
    final l10n = AppLocalizations.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: url));
    } on Object catch (e) {
      _log.warning('copy failed: ${e.runtimeType}');
      if (context.mounted) showAppSnackBar(context, l10n.libraryMenuCopyFailed);
      return;
    }
    if (context.mounted) showAppSnackBar(context, l10n.onlineMenuLinkCopied);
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
