import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../library/state/play/play_requests.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/domain/playback_commands.dart';
import '../../data/tracks/online_track_writer.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/tracks/online_play_context.dart';
import '../../domain/tracks/play_window.dart';
import '../online_data_providers.dart';
import 'online_list_key.dart';

export '../../domain/tracks/online_play_context.dart' show OnlinePlayPage;
export 'online_list_key.dart';

enum OnlinePlayResult {
  played,
  superseded,

  /// The rows could not be written.
  refused,

  /// The player kept its queue and said why.
  declined,
  failed,
}

final _log = Logger('online.play');

/// Plays a tapped row with the rows around it as the queue: the window is
/// written to the library in one transaction, then played. Logs kinds and
/// counts only, never titles or links.
class OnlinePlayAction {
  OnlinePlayAction({
    required this.writer,
    required this.requests,
    required this.commands,
  });

  final OnlineTrackWriter writer;
  final PlayRequests requests;
  final PlaybackCommands commands;

  /// [cards] is the whole queue (`playQueueCards`), [tapped] an index in it.
  /// [onUpserted] gets card id to track id of the rows once the player has
  /// taken them. [cancelled] is asked after the write: true plays nothing. [page]
  /// is the album, playlist or artist page the play started on; without it
  /// the queue is named after the plugin ([sourceName]).
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int? tapped, {
    bool shuffle = false,
    OnlinePlayPage? page,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
    bool Function()? cancelled,
  }) async {
    // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playTracks
    final request = requests.begin();
    int count = 0;
    try {
      final window = playWindow(cards, tapped ?? 0);
      count = window.items.length;
      final ids = await writer.upsertCards(installId, window.items);
      // A newer tap (here or in the library) owns the player now.
      if (!requests.isNewest(request) || (cancelled?.call() ?? false)) {
        return OnlinePlayResult.superseded;
      }
      // reuse-ok: play-start: online play action, a working path outside playIds
      final started = await commands.playTracks(
        ids,
        startIndex: tapped == null ? null : window.index,
        shuffle: shuffle,
        context: onlinePlayContext(sourceName, page: page),
      );
      // A refused play keeps the old queue, so its mark stays too.
      if (!started) return OnlinePlayResult.declined;
      try {
        if (requests.isNewest(request)) {
          onUpserted?.call({
            for (var i = 0; i < ids.length; i++) window.items[i].id: ids[i],
          });
        }
      } on Object catch (e) {
        // The "playing" mark is a nicety: it never fails the play.
        _log.warning('play mark failed: ${e.runtimeType}');
      }
      return OnlinePlayResult.played;
    } on OnlineWriteRefused {
      _log.warning('play refused, $count cards');
      return OnlinePlayResult.refused;
    } on Object catch (e) {
      _log.warning('play failed: ${e.runtimeType}, $count cards');
      return OnlinePlayResult.failed;
    }
  }
}

final onlinePlayActionProvider = Provider<OnlinePlayAction>(
  (ref) => OnlinePlayAction(
    writer: ref.watch(onlineTrackWriterProvider),
    requests: ref.read(playRequestsProvider.notifier),
    commands: ref.watch(playbackCommandsProvider),
  ),
);

/// Card id to library track id, from the last play on a list: lets the page
/// mark the row that is playing.
class PlayedIds extends Notifier<Map<String, TrackId>> {
  PlayedIds(this.key);

  final OnlineListKey key;

  @override
  Map<String, TrackId> build() => const {};

  /// A mark that arrives after the page is gone is dropped.
  void record(Map<String, TrackId> idsByCard) {
    if (!ref.mounted) return;
    state = idsByCard;
  }
}

final playedIdsProvider = NotifierProvider.autoDispose
    .family<PlayedIds, Map<String, TrackId>, OnlineListKey>(PlayedIds.new);
