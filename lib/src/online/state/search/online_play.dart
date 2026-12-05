import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../library/ui/browse/play_actions.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/domain/playback_commands.dart';
import '../../data/tracks/online_track_writer.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/tracks/play_window.dart';
import '../browse/browse_key.dart';
import '../detail/detail_key.dart';
import '../online_data_providers.dart';
import 'online_search_controller.dart' show SearchKey;

enum OnlinePlayResult { played, superseded, refused, failed }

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
  /// [onUpserted] gets card id to track id of the rows just written.
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int tapped, {
    bool shuffle = false,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
  }) async {
    // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playTracks
    final request = requests.begin();
    int count = 0;
    try {
      final window = playWindow(cards, tapped);
      count = window.items.length;
      final ids = await writer.upsertCards(installId, window.items);
      // A newer tap (here or in the library) owns the player now.
      if (!requests.isNewest(request)) return OnlinePlayResult.superseded;
      try {
        onUpserted?.call({
          for (var i = 0; i < ids.length; i++) window.items[i].id: ids[i],
        });
      } on Object catch (e) {
        // The "playing" mark is a nicety: it never stops the play.
        _log.warning('play mark failed: ${e.runtimeType}');
      }
      // reuse-ok: play-start: online play action, a working path outside playIds
      await commands.playTracks(
        ids,
        startIndex: window.index,
        shuffle: shuffle,
        context: PlayContext(PlayContextKind.selection, label: sourceName),
      );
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

/// Which list a play started from, for the "playing" mark: a search results
/// page, one tab of a source page or an album / artist page. Value equality.
sealed class OnlineListKey {
  const OnlineListKey();

  /// The install whose page the list is on.
  String get installId;
}

final class SearchListKey extends OnlineListKey {
  const SearchListKey(this.search);

  final SearchKey search;

  @override
  String get installId => search.installId;

  @override
  bool operator ==(Object other) =>
      other is SearchListKey && other.search == search;

  @override
  int get hashCode => Object.hash(SearchListKey, search);
}

final class BrowseListKey extends OnlineListKey {
  const BrowseListKey(this.page, this.tab);

  final BrowseKey page;
  final int tab;

  @override
  String get installId => page.installId;

  @override
  bool operator ==(Object other) =>
      other is BrowseListKey && other.page == page && other.tab == tab;

  @override
  int get hashCode => Object.hash(BrowseListKey, page, tab);
}

/// An album or artist page: its rows and its play-all queue share one mark.
final class DetailListKey extends OnlineListKey {
  const DetailListKey(this.detail);

  final DetailKey detail;

  @override
  String get installId => detail.browse.installId;

  @override
  bool operator ==(Object other) =>
      other is DetailListKey && other.detail == detail;

  @override
  int get hashCode => Object.hash(DetailListKey, detail);
}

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
