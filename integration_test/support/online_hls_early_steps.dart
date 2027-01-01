import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';

import 'online_hls_fixture.dart';
import 'online_hls_harness.dart';
import 'online_hls_probe.dart';

bool _isFresh(Object? input) => input is Map && input['fresh'] == true;

/// A plugin whose cached `stream` answer is a link the origin refuses (403),
/// as SoundCloud's is after a while: the tapped track must still play, after
/// exactly one more run of `stream` with `fresh`.
Future<void> staleCachedAnswer(
  HlsHarness h,
  PlayProbe probe,
  HlsOrigin origin,
  Map<String, TrackId> ids,
  Future<void> Function(List<String> locators) play,
) async {
  origin.forbidden.add('/st-stale/media.m3u8');
  h.staleItems.add('st');
  await play(['st', 't2']);
  await h.app.pumpUntil(
    () => probe.track() == ids['st'] && probe.sounding(null, hlsSoundFor),
    what: 'the tapped track to play [now=${probe.track()}]',
  );
  final runs = h.runner.calls
      .where(
        (c) => c.script == 'music.stream' && (c.input! as Map)['id'] == 'st',
      )
      .toList();
  expect(runs.map((r) => _isFresh(r.input)), [false, true]);
  expect(origin.hitsOf('/st-stale/media.m3u8'), 1);
  expect(origin.hitsOf('/st/media.m3u8'), 1);
  expect(await h.spy.failureOf(h.spy.of('st').last.uri), isNull);
  h.note(
    'step 5a: stale cached answer: ${runs.length} stream runs '
    '(second fresh), the tapped track plays',
  );
}

/// How long the tapped track must have played to count as playing.
const hlsSoundFor = Duration(seconds: 3);

/// A seek sent after the open was released to mpv but before mpv loaded the
/// file (the load hook ran, no duration yet): the player deliberately ignores
/// a seek while a song is opening. The proof is that playback starts near 0
/// and not at the target, and that a seek once the song plays lands.
Future<void> seekBeforeLoad(
  HlsHarness h,
  PlayProbe probe,
  HlsOrigin origin,
  Map<String, TrackId> ids,
) async {
  // Segment 0 is slow, so the file cannot be open when the hook has run.
  origin.delays['/sk/seg/0.m4s'] = const Duration(milliseconds: 1500);
  final hooks = h.hooks.length;
  await h.c
      .read(playbackCommandsProvider)
      .playTracks([
        ids['sk']!,
        ids['t2']!,
      ], context: const PlayContext(PlayContextKind.songs))
      .timeout(const Duration(seconds: 30));
  await h.app.pumpUntil(
    () => h.hooks.length > hooks,
    what: 'mpv to start loading the file',
    step: const Duration(milliseconds: 5),
  );
  expect(
    await h.number('duration'),
    isNull,
    reason: 'mpv had loaded the file before the seek: the step proves nothing',
  );
  expect(
    probe.controller.loadingNow.isOpening,
    isTrue,
    reason: 'the song is not opening any more: the step proves nothing',
  );
  await probe.controller.seek(const Duration(seconds: 70));
  // Wait for real playback (not merely a load): an applied early seek could
  // arrive just after the load.
  await h.app.pumpUntil(
    () => probe.track() == ids['sk'] && probe.sounding(null, hlsSoundFor),
    what: 'sk to play [pos=${probe.pos()}]',
    timeout: const Duration(seconds: 60),
  );
  expect(
    probe.pos(),
    lessThan(const Duration(seconds: 10)),
    reason: 'the seek while opening was not ignored',
  );
  final landed = await probe.seekSettled(const Duration(seconds: 70));
  await expectLanded(h, landed.timePos, 70);
  origin.delays.remove('/sk/seg/0.m4s');
  h.note(
    'step 5b: seek while opening ignored; a seek while playing landed at '
    '${landed.timePos} s',
  );
}

/// Step 6: no URL, host, proxy token, test key (hex or base64) or "Edit lists"
/// line in the app log; the proxy's 503 count is printed.
void checkLogHygiene(HlsHarness h, {List<Uint8List> secretKeys = const []}) {
  final hexKeys = [
    for (final key in secretKeys)
      key.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
  ];
  final b64Keys = [for (final key in secretKeys) base64Encode(key)];
  bool leaksKey(String line) {
    final lower = line.toLowerCase();
    return hexKeys.any(lower.contains) || b64Keys.any(line.contains);
  }

  String scrub(String line) {
    var out = line.replaceAll(h.token, '<token>');
    for (final hex in hexKeys) {
      out = out.replaceAll(RegExp(hex, caseSensitive: false), '<key>');
    }
    for (final b64 in b64Keys) {
      out = out.replaceAll(b64, '<key>');
    }
    return out;
  }

  final bad = [
    for (final line in h.logs)
      if (line.contains('https://') ||
          line.contains('example.test') ||
          line.contains(h.token) ||
          line.contains('Edit lists') ||
          leaksKey(line))
        scrub(line),
  ];
  for (final line in bad.take(20)) {
    h.note('step 6 offending line: $line');
  }
  final refused = h.logs.where((l) => l.contains(' 503')).length;
  h.note(
    'step 6: ${h.logs.length} log lines, ${bad.length} with a URL, host, '
    'token, key or "Edit lists"; 503 lines: $refused',
  );
  expect(bad, isEmpty);
}
