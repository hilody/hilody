import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/browse/play_actions.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';

import 'online_hls_harness.dart';
import 'online_hls_live_steps.dart';
import 'online_hls_probe.dart';
import 'online_sources_logs.dart';
import 'online_sources_plan.dart';

const _sound = Duration(milliseconds: 200);

/// Search, open, seek and hand-over of one installed source. Every step
/// records its own failure on [r] and the later steps still run when they
/// can; nothing here stops the other sources.
Future<void> runOnlineSource(
  HlsHarness h,
  PlayProbe probe,
  String install,
  SourceSpec spec,
  SourceResult r,
) async {
  final cards = await _search(h, install, spec, r);
  if (cards.isEmpty) return;
  if (!await _open(h, probe, install, spec, cards, r)) return;
  if (spec.liveStream) {
    say('${r.slug}: live radio: seek and next are n/a (no L1)');
    return;
  }
  final seekable = await _seek(h, probe, r);
  await _handOver(h, probe, cards, r, assertGapless: seekable);
  await probe.controller.pause();
}

Future<List<OnlineCard>> _search(
  HlsHarness h,
  String install,
  SourceSpec spec,
  SourceResult r,
) async {
  var best = const <OnlineCard>[];
  var why = 'no result for any query';
  for (final query in spec.queries) {
    try {
      final found = await searchCards(h, install, query, attempts: 2);
      if (found.length > best.length) {
        best = found;
        say('${r.slug}: query "$query": ${found.length} playable results');
      }
      if (found.length >= 2) break;
    } on TestFailure catch (e) {
      why = '"$query": ${e.message}';
    }
  }
  if (best.isEmpty) r.failures.add('search: $why');
  return best;
}

Future<bool> _open(
  HlsHarness h,
  PlayProbe probe,
  String install,
  SourceSpec spec,
  List<OnlineCard> cards,
  SourceResult r,
) async {
  final before = probe.entry();
  final pathBefore = await h.text('path');
  final clock = Stopwatch()..start();
  try {
    final played = await OnlinePlayAction(
      writer: h.c.read(onlineTrackWriterProvider),
      requests: h.c.read(playRequestsProvider.notifier),
      commands: h.c.read(playbackCommandsProvider),
    ).playFrom(install, spec.name, cards, 0);
    if (played != OnlinePlayResult.played) {
      r.failures.add('open: play result ${played.name}');
      return false;
    }
    await probe.waitSound(before, _sound, '${r.slug} to sound');
    r.openMs = clock.elapsedMilliseconds;
    await probe.waitLoaded(changedFrom: pathBefore);
    return true;
  } on TestFailure catch (e) {
    r.failures.add('open: ${e.message}');
    return false;
  }
}

/// Seeks to 50 % while playing; true when it landed within 0.1 s (the
/// answer is then finite and seekable).
Future<bool> _seek(HlsHarness h, PlayProbe probe, SourceResult r) async {
  final span = await h.number('duration') ?? 0;
  if (span <= 0) {
    r.failures.add('seek: no duration');
    return false;
  }
  try {
    final want = span / 2;
    final seek = await probe.seekSettled(
      Duration(milliseconds: (want * 1000).round()),
    );
    r.seek = (seek.timePos - want).toStringAsFixed(3);
    await expectLanded(h, seek.timePos, want);
    return true;
  } on TestFailure catch (e) {
    r.failures.add('seek: ${e.message}');
    return false;
  }
}

Future<void> _handOver(
  HlsHarness h,
  PlayProbe probe,
  List<OnlineCard> cards,
  SourceResult r, {
  required bool assertGapless,
}) async {
  if (cards.length < 2) {
    r.failures.add('handover: one result only, no next entry to measure');
    return;
  }
  try {
    await expectShuffleOff(h);
    // The next entry is opened ahead as soon as this one plays.
    await h.app.pumpUntil(
      () => h.spy.of(cards[1].id).isNotEmpty,
      what: 'the next entry to be opened',
      timeout: const Duration(seconds: 30),
    );
    await Future<void>.delayed(const Duration(seconds: 5));
    final span = await h.number('duration') ?? 0;
    if (span <= 15) {
      say('${r.slug}: track lasts ${span}s: hand-over n/a');
      return;
    }
    await probe.controller.seek(
      Duration(milliseconds: ((span - 3) * 1000).round()),
    );
    final over = await probe.measureHandOver(duration: span);
    r.handover = over.residualMs.toStringAsFixed(0);
    say('${r.slug}: hand-over: $over');
    if (assertGapless) {
      expectGapless(over);
    } else {
      say(
        '${r.slug}: hand-over not asserted: the seek was not verified '
        '(answer not known to be seekable and finite)',
      );
    }
  } on TestFailure catch (e) {
    r.failures.add('handover: ${e.message}');
  }
}
