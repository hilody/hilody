import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/page_shortcut.dart' show pageTakesKeys;
import '../../domain/contract/online_card.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';
import '../../state/match/match_states.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_play.dart';
import '../match/choose_version_sheet.dart';
import '../match/no_player_dialog.dart';
import '../rows/online_card_lines.dart' show onlineCardArtist;

/// Plays the card at [index] of [queue] ([page]: the album, playlist or
/// artist page it is on, if any) and tells the user when it did not
/// work. True when it plays now. The messenger and texts are taken before the first await; [mounted]
/// says whether the page is still there when the rows are written.
///
/// A source that cannot play instead looks up a version of the one song at
/// [index] (the first without one) and plays that.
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
    final at = index ?? 0;
    if (at < 0 || at >= queue.length) return false;
    return _playMatched(
      context,
      installId: installId,
      card: queue[at],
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

Future<bool> _playMatched(
  BuildContext context, {
  required String installId,
  required OnlineCard card,
  required String sourceName,
  required OnlinePlayPage? page,
  required bool shuffle,
  required bool Function() mounted,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  // The row may be gone by the time the lookup answers.
  final controller = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(matchControllerProvider.notifier);
  final PlayKey key = (installId: installId, itemId: card.id);
  final wanted = WantedSong(
    title: card.title,
    artist: onlineCardArtist(card) ?? '',
    album: card.album?.name ?? '',
    durationMs: card.duration?.inMilliseconds,
  );
  var outcome = await controller.play(
    key,
    wanted,
    sourceName: sourceName,
    page: page,
    shuffle: shuffle,
  );
  if (outcome case MatchAsk(:final versions, :final failed)) {
    // A covered page keeps its rows "not sure"; nothing opens over another.
    if (!mounted() || !context.mounted || !pageTakesKeys(context)) return false;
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
      page: page,
    );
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
    case MatchAsk() || MatchIgnored():
      break;
  }
  return false;
}
