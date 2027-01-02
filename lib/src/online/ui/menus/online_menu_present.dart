import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/copy_menu.dart';
import '../../../library/ui/menus/go_to_menu.dart';
import '../../../library/ui/menus/keep_rows.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../../library/ui/menus/song_menu_header.dart';
import '../../../library/ui/menus/web_link_rows.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../playback/state/playback_data_providers.dart';
import '../../../playback/state/stream_store_provider.dart'
    show readTrackCached;
import '../../../playback/ui/track_block.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_favorite_locators_provider.dart';
import '../../state/actions/online_library_state.dart';
import '../../state/actions/online_track_resolve.dart';
import '../../state/match/match_states.dart';
import '../../state/online_data_providers.dart';
import '../match/change_version.dart';
import '../match/open_other_source.dart';
import '../match/playable_ids.dart';
import '../rows/online_card_cover.dart' show onlineCardCoverRef;
import 'browse_song_menu.dart';
import 'online_menu_actions.dart';
import 'online_source_name.dart';
import 'online_song_info_tap.dart';
import 'online_song_menu.dart';

final _log = Logger('online.menu');

/// Whether [id] is in the favourites of [provider], null when that cannot be
/// read within [menuLoadLimit].
Future<bool?> readMenuFavorite(
  ProviderContainer container,
  StreamProvider<Set<String>> provider,
  String id,
) async {
  final sub = container.listen(provider, (_, _) {});
  try {
    final current = sub.read();
    if (current.hasError) return null;
    if (current.hasValue) return current.requireValue.contains(id);
    final ids = await container.read(provider.future).timeout(menuLoadLimit);
    return ids.contains(id);
  } on Object catch (e) {
    _log.warning('favourite state read failed: ${e.runtimeType}');
    return null;
  } finally {
    sub.close();
  }
}

/// Keeps the heart of an open song menu live.
class MenuFavoriteWatch {
  ValueNotifier<bool>? _live;
  ProviderSubscription<AsyncValue<Set<String>>>? _watching;

  /// Watches whether [id] is in [provider], starting at [favorite]; null when
  /// that could not be read, and then there is nothing to watch.
  ValueNotifier<bool>? start(
    ProviderContainer container,
    StreamProvider<Set<String>> provider,
    String id,
    bool? favorite,
  ) {
    if (favorite == null) return null;
    final live = _live = ValueNotifier(favorite);
    _watching = container.listen<AsyncValue<Set<String>>>(provider, (_, next) {
      final ids = next.value;
      if (ids != null) live.value = ids.contains(id);
    }, fireImmediately: true);
    return live;
  }

  /// Stops listening; the menu may still be on screen, leaving.
  void close() {
    _watching?.close();
    _watching = null;
  }

  /// Only once the menu is gone: its bar listens until then.
  void dispose() {
    _live?.dispose();
    _live = null;
  }
}

Future<BrowseLibraryState> _readInLibrary(
  ProviderContainer container,
  String installId,
  OnlineCard card,
) async {
  // Live stations (no duration) have no library row.
  if (card.duration == null) return BrowseLibraryState.none;
  try {
    if (isViewOnlySource(container, installId)) {
      final match = await _readMatch(container, installId, card);
      // A file on the device is hidden from its own menu, not removed here.
      if (match != null && match.targetInstall == null) {
        return BrowseLibraryState.none;
      }
    }
    final inside = await onlineCardInLibrary(
      container,
      installId,
      card,
      timeout: menuLoadLimit,
    ).timeout(menuLoadLimit);
    return inside ? BrowseLibraryState.inside : BrowseLibraryState.outside;
  } on Object catch (e) {
    _log.warning('library membership check failed: ${e.runtimeType}');
    return BrowseLibraryState.unknown;
  }
}

Future<StoredMatch?> _readMatch(
  ProviderContainer container,
  String installId,
  OnlineCard card,
) => container
    .read(playMatchStoreProvider)
    .matchedOf((installId: installId, itemId: card.id))
    .timeout(menuLoadLimit);

/// A local copy, or the song stored whole.
Future<bool> _playsWithoutNetwork(
  ProviderContainer container,
  String installId,
  String locator,
) async {
  final id = await existingOnlineTrackId(container, installId, locator);
  if (id == null) return false;
  return (container.read(localCopiesProvider)?.ready.containsKey(id) ??
          false) ||
      await readTrackCached(container, [id]);
}

/// A browsed card can be checked without creating a track for it.
Future<TrackBlock?> browsedPluginBlock(
  ProviderContainer container,
  AppLocalizations l10n,
  String installId,
  OnlineCard card,
) async {
  try {
    final sources = container.read(remoteSourcesProvider);
    final state = sources.stateOfInstall(installId);
    // A view-only song's version may be on the device: the lookup decides.
    var offline =
        state == TrackSourceState.available &&
        !isViewOnlySource(container, installId) &&
        container.read(networkOfflineProvider);
    if (offline) {
      // A song not looked up in time stays blocked.
      try {
        offline = !await _playsWithoutNetwork(
          container,
          installId,
          card.id,
        ).timeout(const Duration(milliseconds: 500));
      } on Object catch (e) {
        _log.fine('stored song unknown: ${e.runtimeType}');
      }
    }
    return pluginTrackBlock(l10n, (
      state: state,
      name: sources.nameOf(installId),
    ), offline: offline);
  } on Object catch (e) {
    _log.fine('plugin playback state unavailable: ${e.runtimeType}');
    return null;
  }
}

/// Opens the menu of an online song. [ownArtistId] is the artist page the
/// row is on, so the menu never links back to it. Opening and closing the
/// menu writes nothing; a row's action writes what it needs.
Future<void> openOnlineSongMenu(
  BuildContext context, {
  required OnlineCard card,
  required String installId,
  String? ownArtistId,
  bool viaKeyboard = false,
}) {
  // A radio started here ends with the page the menu was opened on.
  final page = pageRouteOf(context);
  final watch = MenuFavoriteWatch();
  return presentMenuPage(
    context,
    (container, root) async {
      final runner = MenuActionRunner(container, root);
      final l10n = AppLocalizations.of(root);
      final messenger = ScaffoldMessenger.maybeOf(root);
      final capabilities =
          container.read(onlineCapabilitiesProvider(installId)) ??
          const OnlineCapabilities();
      final (favorite, library) = await (
        readMenuFavorite(
          container,
          onlineFavoriteLocatorsProvider(installId),
          card.id,
        ),
        _readInLibrary(container, installId, card),
      ).wait;
      final block = await browsedPluginBlock(container, l10n, installId, card);
      final viewOnly = !capabilities.plays;
      StoredMatch? match;
      if (viewOnly) {
        try {
          match = await _readMatch(container, installId, card);
        } on Object catch (e) {
          _log.warning('reading the version failed: ${e.runtimeType}');
        }
      }
      final installed = container.read(installedPluginProvider(installId));
      final source =
          installed.hasValue && installed.value == null && block?.broken == true
          ? container.read(remoteSourcesProvider).nameOf(installId) ??
                l10n.libraryRowPluginGone
          : onlineSourceName(container, installId);
      final canCopy = await readLinkCopyable(
        container,
        installId,
        card.webUrl,
      ).timeout(menuLoadLimit);
      final artists = menuArtistsOf(
        card,
        capabilities,
        ownArtistId: ownArtistId,
      );
      final liveFav = watch.start(
        container,
        onlineFavoriteLocatorsProvider(installId),
        card.id,
        favorite,
      );
      final acts = OnlineMenuActions(container, installId);
      final artistText = card.artists.isNotEmpty
          ? card.artists.map((a) => a.name).join(', ')
          : card.artist;
      final from = match == null
          ? null
          : versionPlaceName(container, l10n, match.targetInstall);
      final duration = card.duration;
      int? track;
      try {
        track = await existingOnlineTrackId(container, installId, card.id);
      } on Object catch (e) {
        _log.fine('stored song unknown: ${e.runtimeType}');
      }
      final elsewhere = await otherSourceOffer(container, l10n, (
        installId: installId,
        card: card,
        track: track == null ? null : TrackId(track),
        entryId: null,
      ));
      var header = songMenuHeader(
        l10n,
        title: card.title,
        art: TrackArt.remote(
          onlineCardCoverRef(installId, card),
          seed: card.id,
        ),
        artist: artistText,
        remote: true,
        sourceName: source,
        duration: card.duration,
      );
      if (viewOnly && block == null) {
        header = header.withNote(
          from != null
              ? l10n.onlineMatchHeadFrom(source, from)
              : [
                  source,
                  if (duration != null) formatClock(duration),
                ].join(' · '),
        );
      }
      final playingFrom = elsewhere?.playingFrom;
      if (playingFrom != null && block == null) {
        header = header.withNote(
          [
            if (duration != null) formatClock(duration),
            l10n.onlineMatchHeadFrom(source, playingFrom),
          ].join(' · '),
        );
      }
      // No row of its own to keep: a view-only song or a live station.
      final keep = viewOnly || card.duration == null || (block?.broken ?? false)
          ? const <MenuItemSpec>[]
          : await loadBrowsedKeepRows(
              container,
              l10n,
              installId: installId,
              title: card.title,
              readIds: () async => [?track],
              loadIds: () async {
                try {
                  final ids = await container
                      .read(onlineTrackWriterProvider)
                      .upsertCards(installId, [card]);
                  return [for (final id in ids) id.value];
                } on Object catch (e) {
                  _log.warning('keep write failed: ${e.runtimeType}');
                  if (messenger != null && messenger.mounted) {
                    showAppSnackBarOn(messenger, l10n.libraryActionFailed);
                  }
                  return null;
                }
              },
            );
      final spec = buildBrowseSongMenu(
        keep: keep,
        block: block,
        l10n: l10n,
        header: header,
        goTo: [
          for (final a in artists)
            GoDestination(
              kind: GoDestKind.artist,
              name: a.name,
              action: MenuAction.run((ctx) => acts.goArtist(ctx, a)),
            ),
        ],
        copy: songCopyFields(
          title: card.title,
          artist: artistText,
          album: card.album?.name,
          webLink: canCopy ? card.webUrl : null,
          sourceName: source,
        ),
        favorite: favorite,
        favoriteLive: liveFav,
        library: library,
        actions: BrowseSongActions(
          setFavorite: (ctx, {required on}) =>
              acts.setFavorite(ctx, card, on: on),
          addToPlaylist: (ctx) => acts.addToPlaylist(ctx, card, stacked: true),
          loadForPlaylist: viewOnly
              ? () => acts.loadForPlaylist(root, card)
              : null,
          addToLibrary: (ctx) => acts.addToLibrary(ctx, card),
          removeFromLibrary: (ctx) => acts.removeFromLibrary(ctx, card),
          playNext: () {
            unawaited(acts.queue(root, runner, [card], next: true));
          },
          enqueue: () {
            unawaited(acts.queue(root, runner, [card], next: false));
          },
        ),
        source: [
          if (viewOnly)
            versionMenuRow(
              l10n,
              from: from,
              open: (ctx) => changeVersion(container, ctx, (
                installId: installId,
                itemId: card.id,
              ), wantedSongOf(card)),
            ),
          // A live station (no duration) has no songs like it.
          if (!viewOnly && capabilities.radio && card.duration != null)
            MenuItemSpec(
              MenuItemId.radio,
              icon: KIcons.startRadio,
              title: l10n.onlineStartRadio,
              subtitle: l10n.onlineStartRadioHint(source),
              action: MenuAction.run(
                (ctx) => acts.radio(
                  ctx,
                  card,
                  source,
                  cancel: cancelOnRoutePop(page),
                ),
              ),
            ),
          if (canCopy)
            openOnSourceRow(
              l10n,
              sourceName: source,
              open: (ctx) => acts.openLink(ctx, card.webUrl!),
            ),
          if (elsewhere != null) otherSourceRow(l10n, elsewhere.open),
        ],
      );
      // One per menu, so its guard covers every tap on this menu's header.
      final infoTap = RemoteSongInfoOpener(
        container,
        () => resolveOnlineTrack(container, installId, card),
      );
      return (
        renderMenu(
          spec,
          l10n,
          runner,
          // No version yet: there is no song to read, and nothing is looked up.
          onHeaderTap: viewOnly && match == null
              ? null
              : (viaKeyboard) => unawaited(infoTap(root, viaKeyboard)),
        ),
        runner,
      );
    },
    viaKeyboard: viaKeyboard,
    cleanup: watch.close,
    onMenuDisposed: watch.dispose,
  );
}
