import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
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

/// Where the log and the engine's load hooks stood: pass it to
/// [playingIsHls] to look only at what a play caused.
typedef PlayMark = ({int logs, int hooks});

PlayMark markPlay(HlsHarness h) => (logs: h.logs.length, hooks: h.hooks.length);

/// Whether the file mpv is playing now was opened as HLS (the engine pinned
/// `mov` for it). The tapped card can fail (a stale signed URL answers 403)
/// and the queue then moves on to a later card, so the question is about
/// the file that actually plays, not the tapped one. Every failed attempt
/// since [mark] is printed, never ignored.
Future<bool> playingIsHls(HlsHarness h, PlayMark mark) async {
  for (final line in h.logs.skip(mark.logs)) {
    if (line.contains('online.proxy: hls ') && line.contains(' http-')) {
      h.note('open attempt failed: ${line.trim()}');
    }
  }
  for (final hook in h.hooks.skip(mark.hooks)) {
    if (hook['stream-open-filename'] == 'kanaru-refused://') {
      h.note('open attempt failed: the engine was handed a refusal');
    }
  }
  final path = await h.text('path');
  final hook = h.hooks.lastWhere(
    (r) => r['path'] == path,
    orElse: () => const {},
  );
  return hook['file-local-options/demuxer-lavf-format'] == 'mov';
}

Future<void> playCard(
  HlsHarness h,
  PlayProbe probe,
  String installId,
  List<OnlineCard> cards,
  int index,
) async {
  final before = await h.text('path');
  final result = await OnlinePlayAction(
    writer: h.c.read(onlineTrackWriterProvider),
    requests: h.c.read(playRequestsProvider.notifier),
    commands: h.c.read(playbackCommandsProvider),
  ).playFrom(installId, 'SoundCloud', cards, index);
  expect(result, OnlinePlayResult.played);
  await probe.waitSound(null, const Duration(milliseconds: 1), 'first sound');
  await probe.waitLoaded(changedFrom: before);
}
