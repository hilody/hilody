import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart';
import '../../state/search/online_search_controller.dart' show SearchKey;

/// Plays the card at [index] of [queue] and tells the user when it did not
/// work. The messenger and texts are taken before the first await; [mounted]
/// says whether the page is still there when the rows are written.
Future<void> playOnlineCard(
  BuildContext context,
  WidgetRef ref, {
  required SearchKey key,
  required String sourceName,
  required List<OnlineCard> queue,
  required int index,
  required bool Function() mounted,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final failedText = AppLocalizations.of(context).libraryPlayFailed;
  final action = ref.read(onlinePlayActionProvider);
  final played = ref.read(playedIdsProvider(key).notifier);
  final result = await action.playFrom(
    key.installId,
    sourceName,
    queue,
    index,
    onUpserted: (ids) {
      if (mounted()) played.record(ids);
    },
  );
  if (result == OnlinePlayResult.refused || result == OnlinePlayResult.failed) {
    showAppSnackBarOn(messenger, failedText);
  }
}
