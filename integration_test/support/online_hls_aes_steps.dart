import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import 'online_hls_early_steps.dart' show hlsSoundFor;
import 'online_hls_fixture.dart';
import 'online_hls_harness.dart';
import 'online_hls_probe.dart';

final _encKey = Uint8List.fromList(const [
  0x10,
  0x21,
  0x32,
  0x43,
  0x54,
  0x65,
  0x76,
  0x87,
  0x98,
  0xa9,
  0xba,
  0xcb,
  0xdc,
  0xed,
  0xfe,
  0x0f,
]);

final _encxKey = Uint8List.fromList(const [
  0x2a,
  0x3b,
  0x4c,
  0x5d,
  0x6e,
  0x7f,
  0x80,
  0x91,
  0xa2,
  0xb3,
  0xc4,
  0xd5,
  0xe6,
  0xf7,
  0x08,
  0x19,
]);

final _explicitIv = Uint8List.fromList(const [
  0x00,
  0x11,
  0x22,
  0x33,
  0x44,
  0x55,
  0x66,
  0x77,
  0x88,
  0x99,
  0xaa,
  0xbb,
  0xcc,
  0xdd,
  0xee,
  0xff,
]);

final _wrongKey = Uint8List.fromList(const [
  0x5a,
  0x6b,
  0x7c,
  0x8d,
  0x9e,
  0xaf,
  0xb0,
  0xc1,
  0xd2,
  0xe3,
  0xf4,
  0x05,
  0x16,
  0x27,
  0x38,
  0x49,
]);

/// All 16-byte AES keys used by the encrypted hermetic tracks (checked by log
/// hygiene so neither hex nor base64 ever reaches a log line).
final List<Uint8List> aesTestKeys = [_encKey, _encxKey, _wrongKey];

/// Registers the AES-128 encrypted tracks (`enc`, `encx`, `encbad`) on
/// [origin].
void registerEncryptedTracks(HlsOrigin origin) {
  origin
    ..addEncryptedTrack('enc', 20, key: _encKey)
    ..addEncryptedTrack('encx', 20, key: _encxKey, explicitIv: _explicitIv)
    ..addEncryptedTrack('encbad', 20, key: _encKey, servedKey: _wrongKey);
}

/// Step 8: Niconico-shaped AES-128 encrypted streams through the proxy.
///
/// - 8a: derived IV (`enc`) plays >= 3 s, seeks to ~120 s and plays on, key
///   fetched once, cookie sent to playlist and key host only (never to CDN).
/// - 8b: explicit IV (`encx`) plays >= 2 s.
/// - 8c: wrong key (`encbad`) cuts with `bad-answer` and one `TrackFailed`
///   notice, then the next track (`t2`) plays.
Future<void> encryptedStreams(
  HlsHarness h,
  PlayProbe probe,
  HlsOrigin origin,
  Map<String, TrackId> ids,
  Future<void> Function(List<String> locators) play,
) async {
  h.cookieItems.addAll(const ['enc', 'encx', 'encbad']);

  // ---- 8a. derived IV, seek, key cached, cross-host cookie isolation ----
  final hitsBefore = origin.hits.length;
  await play(['enc', 't2']);
  await h.app.pumpUntil(
    () => probe.track() == ids['enc'] && probe.sounding(null, hlsSoundFor),
    what:
        'enc to play for $hlsSoundFor [pos=${probe.pos()} now=${probe.track()}]',
  );
  final seek = await probe.seekSettled(const Duration(seconds: 120));
  await expectLanded(h, seek.timePos, 120);
  await h.app.pumpUntil(
    () =>
        probe.track() == ids['enc'] &&
        probe.sounding(null, const Duration(seconds: 122)),
    what: 'enc to play past 122 s after seek [pos=${probe.pos()}]',
    timeout: const Duration(seconds: 60),
  );
  expect(origin.hitsOf('/enc/key'), 1, reason: 'key cached across seek');
  final encHits = origin.hits.skip(hitsBefore).toList();
  final playlistHits = encHits.where((r) => r.path == '/enc/media.m3u8');
  final keyHits = encHits.where((r) => r.path == '/enc/key');
  final cdnHits = encHits.where((r) => r.host == 'cdn.example.test');
  expect(playlistHits, isNotEmpty, reason: 'playlist requested');
  expect(keyHits, hasLength(1), reason: 'key fetched once');
  expect(cdnHits, isNotEmpty, reason: 'init and segments fetched from cdn');
  expect(
    playlistHits.every((r) => r.host == 'stream.example.test' && r.hasCookie),
    isTrue,
    reason: 'playlist request must carry the session cookie',
  );
  expect(
    keyHits.every((r) => r.host == 'stream.example.test' && r.hasCookie),
    isTrue,
    reason: 'key request must carry the session cookie',
  );
  expect(
    cdnHits.every((r) => !r.hasCookie),
    isTrue,
    reason: 'cross-host cdn requests must not carry the cookie',
  );
  expect(await h.spy.failureOf(h.spy.of('enc').last.uri), isNull);
  h.note(
    'step 8: 8a derived IV enc seeked to ${seek.timePos} s in ${seek.ms} ms '
    'and played on; key hits ${origin.hitsOf('/enc/key')}, '
    'cdn hits ${cdnHits.length} (0 cookies)',
  );

  // ---- 8b. explicit IV ----
  await play(['encx', 't2']);
  await h.app.pumpUntil(
    () =>
        probe.track() == ids['encx'] &&
        probe.sounding(null, const Duration(seconds: 2)),
    what: 'encx to play for 2 s [pos=${probe.pos()} now=${probe.track()}]',
  );
  expect(origin.hitsOf('/encx/key'), 1, reason: 'encx key fetched once');
  expect(await h.spy.failureOf(h.spy.of('encx').last.uri), isNull);
  h.note(
    'step 8: 8b explicit IV encx played to '
    '${probe.pos().inMilliseconds / 1000} s; '
    'key hits ${origin.hitsOf('/encx/key')}',
  );

  // ---- 8c. wrong key fails like a crafted segment, next track plays ----
  final cutsBefore = h.cuts.length;
  final failedBefore = probe.notices.whereType<TrackFailed>().length;
  await play(['encbad', 't2']);
  await h.app.pumpUntil(
    () =>
        probe.track() == ids['t2'] &&
        probe.sounding(null, Duration.zero) &&
        probe.notices.whereType<TrackFailed>().length > failedBefore,
    what: 'encbad to fail and t2 to start [now=${probe.track()}]',
    timeout: const Duration(seconds: 60),
  );
  expect(h.cuts.length, greaterThan(cutsBefore), reason: 'no cut for encbad');
  final failure = await h.spy.failureOf(h.spy.of('encbad').last.uri);
  expect(failure?.code, 'bad-answer', reason: 'encbad');
  expect(failure?.kind, RemoteFailureKind.track, reason: 'encbad');
  expect(
    probe.notices.whereType<TrackFailed>().length,
    failedBefore + 1,
    reason: 'encbad: a wrong key shows one TrackFailed, not a quiet end',
  );
  expect(probe.notices.whereType<TrackSkipped>(), isEmpty);
  expect(origin.unknown, isEmpty, reason: 'requests outside the known paths');
  h.note(
    'step 8: 8c wrong key encbad -> ${failure?.code}; t2 plays; '
    'key hits ${origin.hitsOf('/encbad/key')}; unknown ${origin.unknown.length}',
  );
}
