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
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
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

/// Whether the open of the track [locator] (the card id) is an HLS
/// playthrough. Matches by locator, not by position in the spy's records:
/// the engine also opens the next entry ahead and a replaced queue's late
/// prefetch can land in between. Waits up to 30 s for the open to settle
/// (resolve, playlists, init and segment 0 take seconds on a phone); a
/// timeout fails the test.
Future<bool> hlsOpenFor(HlsHarness h, String locator) async {
  for (var i = 0; i < 300; i++) {
    final uri = h.spy.of(locator).lastOrNull?.uri;
    final key = uri == null ? null : canonicalProxyUrl('$uri');
    final p = key == null ? null : h.spy.impl.playthroughs.lookup(key);
    if (p != null && p.format != null) return p.hls != null;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw TestFailure('the open of "$locator" did not settle in 30 s');
}

/// Where the log stood: pass it to [reportOpenAttempts] to look only at what
/// a play caused.
typedef PlayMark = int;

PlayMark markPlay(HlsHarness h) => h.logs.length;

/// Prints every refused open attempt since [mark] (a stale cached answer is
/// refused with 403 / 410) and checks the app's answer to it: at most one
/// fresh stream run per open, and exactly one when an HLS step was refused
/// (a progressive refusal is not logged by kind, so its fresh run only
/// counts against the "at most one"). The slice ends at the first successful `hls open` line, i.e. the
/// tapped card's own open (the engine opens the next entry after it).
void reportOpenAttempts(HlsHarness h, PlayMark mark) {
  final lines = h.logs.skip(mark).toList();
  final end = lines.indexWhere((l) => l.contains('online.proxy: hls open '));
  final open = end < 0 ? lines : lines.take(end).toList();
  final refused = open
      .where((l) => RegExp(r' http-(403|410)\b').hasMatch(l))
      .toList();
  final fresh = open.where((l) => l.contains('fresh resolve')).length;
  for (final line in refused) {
    h.note('open attempt refused: ${line.trim()}');
  }
  h.note('open attempts refused: ${refused.length}; fresh stream runs: $fresh');
  expect(fresh, lessThanOrEqualTo(1), reason: 'fresh is spent once per open');
  if (refused.isNotEmpty) {
    expect(fresh, 1, reason: 'a refused HLS open is resolved fresh once');
  }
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

/// Gapless between two HLS tracks: replays card 0, waits until the next entry
/// is open and a listener's margin has passed, seeks near the end of card 0 and measures the hand-over. The
/// real gap (`HandOver.residualMs`) must be at most the phase's 50 ms on
/// both shells (the spike measured 3-17 ms on the phone).
Future<void> liveHandOver(
  HlsHarness h,
  PlayProbe probe,
  String install,
  List<OnlineCard> cards,
) async {
  await playCard(h, probe, install, cards, 0);
  await probe.waitLoaded();
  await expectShuffleOff(h);
  // The next entry is opened as soon as this one plays; a listener reaches
  // the end minutes later. Wait for that open to settle, then a fixed margin
  // (the time a listener gives it), not for any line the app logs.
  if (!await hlsOpenFor(h, cards[1].id)) {
    h.skip('hand-over', 'the next entry did not open as HLS');
    return;
  }
  await Future<void>.delayed(const Duration(seconds: 5));
  final span = Duration(
    milliseconds: (((await h.number('duration')) ?? 0) * 1000).round(),
  );
  if (span <= const Duration(seconds: 15)) {
    h.skip('hand-over', 'the track lasts only $span');
    return;
  }
  await probe.controller.seek(span - const Duration(seconds: 3));
  final handOver = await probe.measureHandOver(
    duration: span.inMilliseconds / 1000,
  );
  h.note('hand-over: $handOver');
  expectGapless(handOver);
}

/// Plays the queue in the order it was built, as the "next" checks need: the
/// user's own shuffle and repeat settings (the phone keeps them) would make
/// the next entry any card. Turns both off through the player's own
/// controller and returns the function that puts the previous values back
/// (repeat, its counted plays, shuffle) and flushes the settings file, so a
/// force-stop right after cannot lose them. Call it in the test body's
/// `finally`: after a pass the app is unmounted and its controller closed
/// before any tearDown runs.
Future<Future<void> Function()> pinPlayOrder(HlsHarness h) async {
  final controller = h.c.read(playerControllerProvider);
  // The saved session is the controller's first task: read the user's modes
  // only after it, not the empty start state.
  await controller.settled();
  final before = await controller.queueView.first;
  await controller.setShuffle(false);
  await controller.setRepeat(RepeatMode.off);
  h.note(
    'play order pinned (was shuffle ${before.shuffled}, '
    'repeat ${before.repeat.name} x${before.repeatTimes})',
  );
  return () async {
    await controller.setRepeat(before.repeat);
    if (before.repeatTimes > 0) {
      await controller.setRepeatTimes(before.repeatTimes);
    }
    await controller.setShuffle(before.shuffled);
    await controller.settled();
    await h.c.read(settingsStoreProvider).flush();
  };
}

/// Fails clearly when the queue is shuffled: "the next entry" would not be
/// the next card.
Future<void> expectShuffleOff(HlsHarness h) async {
  final view = await h.c.read(playerControllerProvider).queueView.first;
  expect(
    view.shuffled,
    isFalse,
    reason: 'shuffle is on: cards[1] is not the next entry',
  );
}
