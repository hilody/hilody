import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../library/state/play/play_requests.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../data/run/online_browse_client.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../online_browse_providers.dart';
import '../search/online_play.dart';

final _log = Logger('online.radio');

/// Most cards a radio queue holds, the seed included.
const maxRadioCards = 200;

/// The queue of a radio from [seed]: the seed, then the track cards of
/// [page] in order, a repeated id and the seed again dropped, at most
/// [maxRadioCards].
List<OnlineCard> radioQueue(OnlineCard seed, OnlinePage page) {
  final seen = {seed.id};
  final queue = [seed];
  for (final section in page.sections) {
    for (final c in section.cards) {
      if (queue.length >= maxRadioCards) return queue;
      if (c.kind == OnlineCardKind.track && seen.add(c.id)) queue.add(c);
    }
  }
  return queue;
}

/// Starts a radio: a new queue made of a song and the songs the plugin's
/// `music.related` script gives for it.
class OnlineRadio {
  OnlineRadio({
    required this.client,
    required this.requests,
    required this.action,
  });

  final OnlineBrowseClient client;
  final PlayRequests requests;
  final OnlinePlayAction action;

  final _running = <(String, String)>{};

  /// Takes its request number when called (before the first await), runs one
  /// `music.related` call and plays [seed] then its related tracks, unless a newer
  /// play started meanwhile ([OnlinePlayResult.superseded], nothing played).
  /// A second start for the same seed while one runs is ignored the same way.
  /// A failed or empty answer is [OnlinePlayResult.failed]: a radio of the
  /// seed alone is not a radio.
  Future<OnlinePlayResult> start(
    String installId,
    DeclaredScripts scripts,
    OnlineCard seed,
    String sourceName, {
    required RunCancel cancel,
  }) async {
    final busy = (installId, seed.id);
    if (!_running.add(busy)) return OnlinePlayResult.superseded;
    // reuse-ok: play-request: radio, number taken on press, isNewest right before playFrom
    final request = requests.begin();
    try {
      final OnlineResult<PageRead> result;
      try {
        // A bad id is refused synchronously, before any run starts.
        result = await client.related(
          scripts,
          seed.id,
          cancel: cancel,
          aiOptions: null,
        );
      } on ArgumentError {
        return requests.isNewest(request)
            ? OnlinePlayResult.failed
            : OnlinePlayResult.superseded;
      } on Object catch (e) {
        _log.warning('related crashed: ${e.runtimeType}');
        return requests.isNewest(request)
            ? OnlinePlayResult.failed
            : OnlinePlayResult.superseded;
      }
      if (!requests.isNewest(request)) return OnlinePlayResult.superseded;
      switch (result) {
        case OnlineAbandoned():
          return OnlinePlayResult.superseded;
        case OnlineFailed():
          return OnlinePlayResult.failed;
        case OnlineOk(:final value):
          final queue = radioQueue(seed, value.page);
          if (queue.length < 2) return OnlinePlayResult.failed;
          return await action.playFrom(
            installId,
            sourceName,
            queue,
            null,
            cancelled: () => cancel.isCancelled,
          );
      }
    } finally {
      _running.remove(busy);
    }
  }
}

final onlineRadioProvider = Provider<OnlineRadio>(
  (ref) => OnlineRadio(
    client: ref.watch(onlineBrowseClientProvider),
    requests: ref.read(playRequestsProvider.notifier),
    action: ref.watch(onlinePlayActionProvider),
  ),
);
