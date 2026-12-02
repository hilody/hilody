import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/online/data/proxy/proxy_paths.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/state/search/online_search_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/search/play_queue_cards.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import 'online_hls_harness.dart';
import 'online_hls_probe.dart';

Future<List<OnlineCard>> searchCards(
  HlsHarness h,
  String installId,
  String query,
) async {
  final key = (installId: installId, query: query);
  final sub = h.c.listen(onlineSourceSearchProvider(key), (_, _) {});
  addTearDown(sub.close);
  await h.app.pumpUntil(
    () {
      final v = h.c.read(onlineSourceSearchProvider(key));
      if (v is SearchFailed) {
        throw TestFailure('live search failed: ${v.failure.kind.name}');
      }
      return v is SearchResults;
    },
    what: 'results of "$query"',
    timeout: const Duration(seconds: 60),
  );
  return playQueueCards(
    (h.c.read(onlineSourceSearchProvider(key)) as SearchResults).sections,
  );
}

bool isHlsOpen(HlsHarness h) {
  final uri = h.spy.opens.lastOrNull?.uri;
  final key = uri == null ? null : canonicalProxyUrl('$uri');
  return key != null && h.spy.impl.playthroughs.lookup(key)?.hls != null;
}

Future<void> playCard(
  HlsHarness h,
  PlayProbe probe,
  String installId,
  List<OnlineCard> cards,
  int index,
) async {
  final result = await OnlinePlayAction(
    writer: h.c.read(onlineTrackWriterProvider),
    requests: h.c.read(playRequestsProvider.notifier),
    commands: h.c.read(playbackCommandsProvider),
  ).playFrom(installId, 'SoundCloud', cards, index);
  expect(result, OnlinePlayResult.played);
  await probe.waitSound(null, const Duration(milliseconds: 1), 'first sound');
}
