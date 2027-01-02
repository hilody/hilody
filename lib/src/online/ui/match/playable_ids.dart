import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/router_top_location.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/state/now_playing_panel.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';
import '../../state/match/list_feeder.dart' show MatchSong;
import '../../state/match/match_all.dart';
import '../../state/match/match_states.dart';
import '../../state/online_data_providers.dart';
import '../menus/online_source_name.dart';
import '../menus/save_playlist_dialog.dart' show showMatchAllDialog;
import '../rows/online_card_lines.dart' show onlineCardArtist;
import 'choose_version_sheet.dart';
import 'no_player_dialog.dart';

/// Whether the songs of [installId] only play as versions from elsewhere: they
/// have no rows of their own.
bool isViewOnlySource(ProviderContainer container, String installId) =>
    container.read(onlineCapabilitiesProvider(installId))?.plays == false;

WantedSong wantedSongOf(OnlineCard card) => WantedSong(
  title: card.title,
  artist: onlineCardArtist(card) ?? '',
  album: card.album?.name ?? '',
  durationMs: card.duration?.inMilliseconds,
);

/// Where a version plays from, as said to the user: a source's name, or the
/// Library copy ([targetInstall] null).
String versionPlaceName(
  ProviderContainer container,
  AppLocalizations l10n,
  String? targetInstall,
) => targetInstall == null
    ? l10n.onlineMatchLibraryCopy
    : container.read(remoteSourcesProvider).nameOf(targetInstall) ?? '';

/// The track rows that saving or queueing [card] writes. A source that plays
/// writes the card's own row. A view-only one looks a version up and, when
/// unsure, asks with the sheet; picking there saves and plays nothing.
///
/// Null when there is nothing to write: the sheet was closed, the page that
/// asked was left, or the user has already been told why. Throws when a row
/// cannot be written.
///
/// [overMenu]: the menu that asked stays open; closing it gives the sheet up.
Future<List<TrackId>?> playableIdsOf(
  BuildContext context,
  String installId,
  OnlineCard card, {
  ProviderContainer? container,
  bool overMenu = false,
}) async {
  final scope = container ?? ProviderScope.containerOf(context, listen: false);
  if (!isViewOnlySource(scope, installId)) {
    return scope.read(onlineTrackWriterProvider).upsertCards(installId, [card]);
  }
  final l10n = AppLocalizations.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(navigator.context);
  final invoking = topRouteOf(navigator);
  final page = routerTopLocation(navigator.context);
  // Nothing opens over a page or a tab the user went on to. The menu that
  // asked, or a row that scrolled away, may be gone meanwhile.
  bool stillHere() =>
      navigator.mounted &&
      // The root context of a menu sees neither a tab change nor Now Playing.
      routerTopLocation(navigator.context) == page &&
      !scope.read(nowPlayingPanelProvider).open &&
      (!context.mounted ||
          TickerMode.getValuesNotifier(context).value.enabled) &&
      (identical(topRouteOf(navigator), invoking) ||
          !overMenu && invoking is PopupRoute && !invoking.isActive);

  final PlayKey key = (installId: installId, itemId: card.id);
  final wanted = wantedSongOf(card);
  final controller = scope.read(matchControllerProvider.notifier);
  switch (await controller.find(key, wanted)) {
    case MatchFound(:final track):
      return [track];
    case MatchAsk(:final versions, :final failed):
      if (!stillHere()) return null;
      final picked = await showChooseVersionSheet(
        navigator.context,
        wanted: wanted,
        versions: versions,
        failed: failed,
      );
      if (picked == null) return null;
      final track = await controller.remember(key, picked);
      return track == null ? null : [track];
    case MatchNoPlayer():
      if (stillHere()) {
        await showNoPlayerDialog(
          navigator.context,
          sourceName: onlineSourceName(scope, installId),
        );
      }
    case MatchOffline():
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, l10n.onlineOfflineTitle);
      }
    case MatchError():
      throw StateError('no version could be looked up');
    case MatchPlayed() || MatchIgnored():
      break;
  }
  return null;
}

/// What [matchAll] found: the versions in the songs' order, how many songs had
/// none or could not be searched, and whether songs past [maxMatchedSongs]
/// were left out.
typedef MatchedSongs = ({
  List<TrackId> ids,
  int skipped,
  int unreached,
  bool capped,
});

/// One run at a time per app container.
final _matching = Expando<bool>('online match running');

/// [playableIdsOf] for the many songs of a view-only source at once: a dialog
/// shows how far it is, and no song asks with a sheet.
///
/// Null when nothing is to be written: the user cancelled (then [cancelled] is
/// said), closed after a failure ([failed]), no source plays, or a run is
/// already open.
Future<MatchedSongs?> matchAll(
  BuildContext context,
  ProviderContainer container,
  String installId,
  List<OnlineCard> cards, {
  required String title,
  required String name,
  String? cancelled,
  String? failed,
}) async {
  final seen = <String>{};
  final songs = <MatchSong>[
    for (final card in cards)
      if (card.kind == OnlineCardKind.track && seen.add(card.id))
        (
          key: (installId: installId, itemId: card.id),
          wanted: wantedSongOf(card),
        ),
  ];
  if (songs.isEmpty) {
    return (ids: <TrackId>[], skipped: 0, unreached: 0, capped: false);
  }
  if (_matching[container] ?? false) return null;
  _matching[container] = true;
  try {
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.maybeOf(navigator.context);
    final match = MatchAll(container, songs);
    await showMatchAllDialog(context, match: match, title: title, name: name);
    final state = match.state.value;
    if (!match.cancelled && state is MatchAllDone) {
      if (state.ids.isNotEmpty || !state.noPlayer) {
        return (
          ids: state.ids,
          skipped: state.skipped,
          unreached: state.unreached,
          capped: match.capped,
        );
      }
      if (navigator.mounted) {
        await showNoPlayerDialog(
          navigator.context,
          sourceName: onlineSourceName(container, installId),
        );
      }
      return null;
    }
    final text = !match.cancelled && state is MatchAllFailed
        ? failed
        : cancelled;
    if (text != null && messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, text);
    }
    return null;
  } finally {
    _matching[container] = false;
  }
}

/// What to add to "done" about the songs left out; null when none were.
/// [capped] false when "done" says the cap itself.
String? matchedNote(
  AppLocalizations l10n,
  MatchedSongs matched, {
  bool capped = true,
}) {
  final parts = [
    if (capped && matched.capped) l10n.onlineMatchCapped(maxMatchedSongs),
    if (matched.skipped > 0) l10n.onlineMatchSkipped(matched.skipped),
    if (matched.unreached > 0) l10n.onlineMatchUnreached(matched.unreached),
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

/// [nothing] for a run that took no version: songs that could not be searched
/// are said, as they may have one.
String noMatchText(
  AppLocalizations l10n,
  String nothing,
  MatchedSongs matched,
) => matched.unreached == 0
    ? nothing
    : '$nothing. ${l10n.onlineMatchUnreached(matched.unreached)}';
