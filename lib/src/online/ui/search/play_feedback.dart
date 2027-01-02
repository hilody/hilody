import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/page_shortcut.dart' show pageTakesKeys;
import '../../domain/contract/online_card.dart';
import '../../domain/tracks/online_play_context.dart';
import '../../domain/tracks/play_window.dart';
import '../../state/match/list_feeder.dart';
import '../../state/match/match_states.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_play.dart';
import '../match/choose_version_sheet.dart';
import '../match/no_player_dialog.dart';
import '../match/playable_ids.dart' show wantedSongOf;

/// Plays the card at [index] of [queue] ([page]: the album, playlist or
/// artist page it is on, if any) and tells the user when it did not
/// work. True when it plays now. The messenger and texts are taken before the first await; [mounted]
/// says whether the page is still there when the rows are written.
///
/// A source that cannot play instead looks up versions: of the song at [index]
/// and the ones after it, or of the whole [queue] ([index] null, or
/// [shuffle]), see [ListFeeder].
Future<bool> playOnlineCard(
  BuildContext context,
  WidgetRef ref, {
  required String installId,
  required OnlineListKey listKey,
  required String sourceName,
  required List<OnlineCard> queue,
  required int? index,
  required bool Function() mounted,
  bool shuffle = false,
  OnlinePlayPage? page,
}) async {
  if (ref.read(onlineCapabilitiesProvider(installId))?.plays == false) {
    final at = shuffle ? null : index;
    if (queue.isEmpty || at != null && (at < 0 || at >= queue.length)) {
      return false;
    }
    return playViewOnlyCards(
      context,
      installId: installId,
      cards: queue,
      tapped: at,
      sourceName: sourceName,
      page: page,
      shuffle: shuffle,
      mounted: mounted,
    );
  }
  final messenger = ScaffoldMessenger.of(context);
  final failedText = AppLocalizations.of(context).libraryPlayFailed;
  final action = ref.read(onlinePlayActionProvider);
  final played = ref.read(playedIdsProvider(listKey).notifier);
  final result = await action.playFrom(
    installId,
    sourceName,
    queue,
    index,
    shuffle: shuffle,
    page: page,
    onUpserted: (ids) {
      if (mounted()) played.record(ids);
    },
  );
  if (result == OnlinePlayResult.refused || result == OnlinePlayResult.failed) {
    showAppSnackBarOn(messenger, failedText);
  }
  return result == OnlinePlayResult.played;
}

/// The longest list one play of a view-only source goes through.
const _listMax = 200;

/// Plays songs of a view-only source. [tapped] is the song the user chose: it
/// plays (or asks) and the rows after it follow. Null plays them all, from the
/// first that has a version.
Future<bool> playViewOnlyCards(
  BuildContext context, {
  required String installId,
  required List<OnlineCard> cards,
  required String sourceName,
  required bool Function() mounted,
  int? tapped,
  OnlinePlayPage? page,
  bool shuffle = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  // The row may be gone by the time the lookup answers.
  final container = ProviderScope.containerOf(context, listen: false);
  final controller = container.read(matchControllerProvider.notifier);
  final feeder = container.read(listFeederProvider);
  var ordered = cards;
  var from = tapped ?? 0;
  if (shuffle) {
    ordered = List.of(cards)..shuffle();
  } else if (container.read(playQueueProvider).state().shuffled) {
    // The player's shuffle is on, so as `playTracks` does for a source that
    // plays: the chosen song (else the first), then all the others, the ones
    // before it too, in random order.
    final (:items, :index) = playWindow(cards, from, max: _listMax);
    final others = List.of(items)
      ..removeAt(index)
      ..shuffle();
    ordered = [items[index], ...others];
    from = 0;
  }
  final songs = <MatchSong>[
    for (final card in ordered.skip(from).take(_listMax))
      (
        key: (installId: installId, itemId: card.id),
        wanted: wantedSongOf(card),
      ),
  ];

  MatchOutcome outcome;
  if (tapped == null) {
    outcome = await feeder.playAll(
      songs,
      sourceName: sourceName,
      page: page,
      shuffle: shuffle,
    );
  } else {
    final (:key, :wanted) = songs.first;
    // One object per play: the rest of the list is appended to exactly it.
    final owner = onlinePlayContext(sourceName, page: page);
    outcome = await controller.play(
      key,
      wanted,
      sourceName: sourceName,
      context: owner,
    );
    if (outcome case MatchAsk(:final versions, :final failed)) {
      // A covered page keeps its rows "not sure"; nothing opens over another.
      if (!mounted() || !context.mounted || !pageTakesKeys(context)) {
        return false;
      }
      final picked = await showChooseVersionSheet(
        context,
        wanted: wanted,
        versions: versions,
        failed: failed,
      );
      if (picked == null) return false;
      outcome = await controller.choose(
        key,
        picked,
        sourceName: sourceName,
        wanted: wanted,
        context: owner,
      );
    }
    if (outcome case MatchPlayed(started: true)) {
      feeder.follow(owner, songs.sublist(1));
    }
  }
  switch (outcome) {
    case MatchPlayed(:final started):
      return started;
    case MatchNoPlayer():
      if (mounted() && context.mounted && pageTakesKeys(context)) {
        await showNoPlayerDialog(context, sourceName: sourceName);
      }
    case MatchOffline():
      showAppSnackBarOn(messenger, l10n.onlineOfflineTitle);
    case MatchError():
      showAppSnackBarOn(messenger, l10n.libraryPlayFailed);
    case MatchAsk() || MatchFound() || MatchIgnored():
      break;
  }
  return false;
}
