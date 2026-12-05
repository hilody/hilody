import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../data/tracks/online_track_writer.dart';
import '../../domain/contract/online_card.dart';
import '../online_data_providers.dart';

/// Writes the rows of cards the user queues or adds, only when they press.
class OnlineQueueActions {
  OnlineQueueActions(this._writer);

  final OnlineTrackWriter _writer;

  /// The track ids of [cards] (tracks only, in order, a repeated id once),
  /// written in chunks of [maxUpsertCards]: each chunk is its own
  /// transaction. Throws what the writer throws. Empty [cards] write nothing.
  Future<List<TrackId>> upsert(String installId, List<OnlineCard> cards) async {
    final seen = <String>{};
    final unique = [
      for (final c in cards)
        if (c.kind == OnlineCardKind.track && seen.add(c.id)) c,
    ];
    final ids = <TrackId>[];
    for (var i = 0; i < unique.length; i += maxUpsertCards) {
      final end = i + maxUpsertCards < unique.length
          ? i + maxUpsertCards
          : unique.length;
      ids.addAll(await _writer.upsertCards(installId, unique.sublist(i, end)));
    }
    return ids;
  }
}

final onlineQueueActionsProvider = Provider<OnlineQueueActions>(
  (ref) => OnlineQueueActions(ref.watch(onlineTrackWriterProvider)),
);
