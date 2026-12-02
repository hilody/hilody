import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/online/data/proxy/proxy_paths.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/state/search/online_search_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/search/play_queue_cards.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import 'online_hls_harness.dart';
import 'online_hls_probe.dart';

/// The cards of [query], retrying a `busy` answer (the plugin rate-limits
/// searches) after a growing pause, at most [attempts] times. An empty list
/// when it stays busy; any other failure throws.
Future<List<OnlineCard>> searchCards(
  HlsHarness h,
  String installId,
  String query, {
  int attempts = 3,
}) async {
  final key = (installId: installId, query: query);
  for (var attempt = 1; attempt <= attempts; attempt++) {
    final sub = h.c.listen(onlineSourceSearchProvider(key), (_, _) {});
    try {
      var busy = false;
      await h.app.pumpUntil(
        () {
          final v = h.c.read(onlineSourceSearchProvider(key));
          if (v is SearchFailed) {
            if (v.failure.kind != OnlineFailureKind.busy) {
              throw TestFailure('live search failed: ${v.failure.kind.name}');
            }
            busy = true;
            return true;
          }
          return v is SearchResults;
        },
        what: 'results of "$query"',
        timeout: const Duration(seconds: 60),
      );
      if (!busy) {
        return playQueueCards(
          (h.c.read(onlineSourceSearchProvider(key)) as SearchResults).sections,
        );
      }
    } finally {
      sub.close();
    }
    h.note('"$query": search busy (attempt $attempt of $attempts)');
    h.c.invalidate(onlineSourceSearchProvider(key));
    if (attempt < attempts) {
      await Future<void>.delayed(Duration(seconds: 5 * attempt));
    }
  }
  h.skip('search "$query"', 'busy after $attempts attempts');
  return const [];
}

/// Whether the open that [h]'s engine made at index [from] of the spy's
/// records (the current track's open: later ones are prefetches of the next
/// entry) is an HLS playthrough. Waits up to 15 s for that open to settle,
/// so a late answer is not read as "not HLS".
Future<bool> hlsOpenAt(HlsHarness h, int from) async {
  for (var i = 0; i < 150; i++) {
    final uri = h.spy.opens.length > from ? h.spy.opens[from].uri : null;
    final key = uri == null ? null : canonicalProxyUrl('$uri');
    final p = key == null ? null : h.spy.impl.playthroughs.lookup(key);
    if (p != null && p.format != null) return p.hls != null;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw TestFailure('the open at index $from did not settle in 15 s');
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
