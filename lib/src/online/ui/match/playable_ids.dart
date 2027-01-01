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
import '../../state/match/match_states.dart';
import '../../state/online_data_providers.dart';
import '../menus/online_source_name.dart';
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
