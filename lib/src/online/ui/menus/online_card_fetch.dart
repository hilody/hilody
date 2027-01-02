import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: only the type RunCancel, passed in by the caller
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/failure/online_failure.dart';
import '../../state/actions/online_fetch_play.dart';
import '../../state/match/match_states.dart';
import '../../state/search/online_play.dart';
import '../match/playable_ids.dart' show isViewOnlySource;
import '../search/play_feedback.dart';

/// Plays an album, playlist or artist [card]: fetches its page, then plays it
/// in page order ([shuffle] starts from a random track). Shared by the card
/// menu and the top result card's Phát button. Nothing plays when [cancel]
/// fires or a newer play starts; a failed fetch shows the "could not play"
/// toast. The messenger is taken before the first await.
Future<void> playDetailCard(
  ProviderContainer container,
  BuildContext context, {
  required String installId,
  required String sourceName,
  required OnlineCard card,
  required RunCancel cancel,
  bool shuffle = false,
}) async {
  final failed = AppLocalizations.of(context).libraryPlayFailed;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final viewOnly = isViewOnlySource(container, installId);
  // A pause or Stop while the page is fetched counts too.
  final untouched = viewOnly ? playerUntouched(container) : null;
  final result = await container
      .read(onlineFetchPlayProvider)
      .play(
        installId,
        sourceName,
        card.kind,
        card.id,
        title: card.title,
        cancel: cancel,
        shuffle: shuffle,
        playList: !viewOnly
            ? null
            : (cards) async {
                if (cancel.isCancelled || !context.mounted || !untouched!()) {
                  return OnlinePlayResult.superseded;
                }
                final played = await playViewOnlyCards(
                  context,
                  installId: installId,
                  cards: cards,
                  sourceName: sourceName,
                  page: (kind: card.kind, title: card.title),
                  shuffle: shuffle,
                  mounted: () => context.mounted,
                );
                // What went wrong has been said already.
                return played
                    ? OnlinePlayResult.played
                    : OnlinePlayResult.superseded;
              },
      );
  if ((result == OnlinePlayResult.failed ||
          result == OnlinePlayResult.refused) &&
      messenger != null &&
      messenger.mounted) {
    showAppSnackBarOn(messenger, failed);
  }
}

/// The track cards of an album, playlist or artist [card], from one run of
/// its page script. Null when nothing is to be done: the run was abandoned,
/// [root] is gone, or it failed or held no track (a toast says so, or
/// [onFailed] is told instead).
Future<List<OnlineCard>?> loadDetailCardTracks(
  ProviderContainer container,
  BuildContext root, {
  required String installId,
  required OnlineCard card,
  required RunCancel cancel,
  VoidCallback? onFailed,
}) async {
  final failed = AppLocalizations.of(root).libraryMenuQueueFailed;
  final loaded = await container
      .read(onlineCardLoaderProvider)
      .load(installId, card.kind, card.id, cancel: cancel);
  if (!root.mounted || loaded is OnlineAbandoned) return null;
  if (loaded is! OnlineOk<List<OnlineCard>> || loaded.value.isEmpty) {
    onFailed == null ? showAppSnackBar(root, failed) : onFailed();
    return null;
  }
  return loaded.value;
}
