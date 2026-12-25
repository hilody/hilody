import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart';

/// Plays the card at [index] of [queue] ([page]: the album, playlist or
/// artist page it is on, if any) and tells the user when it did not
/// work. True when it plays now. The messenger and texts are taken before the first await; [mounted]
/// says whether the page is still there when the rows are written.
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
