import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/media_kit_engine.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:media_kit/media_kit.dart';

import '../../support/async_settle.dart';
import '../support/remote_loopback.dart';

/// Opt-in: loads libmpv. Run with
/// `HILODY_MPV_SMOKE=1 flutter test test/playback/data/media_kit_engine_sounding_smoke_test.dart`.
/// `ao=null`: nothing is played aloud, but mpv still runs its play loop, so
/// `core-idle` behaves as with sound.
final _enabled = Platform.environment['HILODY_MPV_SMOKE'] == '1';

/// A server whose body can be held before the first byte and cut after a
/// number of bytes until the test lets it go on.
class _StallServer {
  _StallServer(this._http, this.body);

  static Future<_StallServer> start(Uint8List body) async {
    late _StallServer self;
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    self = _StallServer(http, body);
    http.listen((r) => unawaited(self._serve(r)));
    return self;
  }

  final HttpServer _http;
  final Uint8List body;

  /// Awaited before the first byte of every response (null = no wait).
  Completer<void>? firstByteGate;

  /// Bytes sent before the body stops until [stallGate] completes.
  int? stallAfter;
  Completer<void>? stallGate;

  String urlOf(String token, String id) =>
      'http://127.0.0.1:${_http.port}/$token/source-plugin/inst-1/$id';

  Future<void> _serve(HttpRequest r) async {
    try {
      await firstByteGate?.future;
      var from = 0;
      final m = RegExp(r'bytes=(\d*)-')
          .firstMatch(r.headers.value('range') ?? '');
      if (m != null && m[1]!.isNotEmpty) from = int.parse(m[1]!);
      final res = r.response
        ..statusCode = m == null ? 200 : 206
        ..headers.contentType = ContentType('audio', 'mpeg')
        ..headers.set('accept-ranges', 'bytes')
        ..contentLength = body.length - from;
      if (m != null) {
        res.headers.set(
          'content-range',
          'bytes $from-${body.length - 1}/${body.length}',
        );
      }
      final cut = stallAfter;
      if (cut != null && from < cut) {
        res.add(Uint8List.sublistView(body, from, cut));
        await res.flush();
        await stallGate?.future;
        from = cut;
      }
      res.add(Uint8List.sublistView(body, from));
      await res.close();
    } on Object {
      // the client went away (the engine was disposed): nothing to serve
    }
  }

  Future<void> close() => _http.close(force: true);
}

void main() {
  late _StallServer server;
  late Directory dir;
  final tokens = <String>[];

  setUpAll(() async {
    if (!_enabled) return;
    MediaKit.ensureInitialized();
    final mp3 = File('integration_test/fixtures/music/none.mp3')
        .readAsBytesSync();
    final copies = (20 * 1024 * 1024 / mp3.length).ceil();
    final bytes = BytesBuilder(copy: false);
    for (var i = 0; i < copies; i++) {
      bytes.add(mp3);
    }
    server = await _StallServer.start(bytes.takeBytes());
    dir = Directory.systemTemp.createTempSync('kanaru_sounding');
    File('${dir.path}/a.mp3').writeAsBytesSync(mp3);
  });
  tearDownAll(() async {
    if (!_enabled) return;
    await server.close();
    dir.deleteSync(recursive: true);
  });

  EngineToken tok(int id) =>
      EngineToken(entryId: id, generation: 1, handoff: id);

  Future<(MediaKitEngine, SmokeRemotePort, List<(int, bool)>)> rig() async {
    final port = SmokeRemotePort();
    final engine = MediaKitEngine(
      player: Player(configuration: const PlayerConfiguration()),
      remote: port,
    );
    await engine.set('ao', 'null');
    addTearDown(engine.dispose);
    final clock = Stopwatch()..start();
    final timeline = <(int, bool)>[];
    engine.sounding.listen((v) => timeline.add((clock.elapsedMilliseconds, v)));
    return (engine, port, timeline);
  }

  String newUrl(SmokeRemotePort port, String id) {
    final t = newProxyToken();
    tokens.add(t);
    final url = server.urlOf(t, id);
    port.allow(url);
    return url;
  }

  void note(String what, List<(int, bool)> t) => debugPrint(
    '[sounding] $what: ${t.map((e) => '${e.$1}ms=${e.$2}').join(' ')}',
  );

  const skipMsg = 'set HILODY_MPV_SMOKE=1 to load libmpv';

  test('a held first byte is silent until the data comes', () async {
    final (engine, port, timeline) = await rig();
    final url = newUrl(port, 'held');
    server.firstByteGate = Completer<void>();
    await engine.load(EngineMedia.remote(tok(1), url), play: true);
    // reuse-ok: test-real-sleep: negative-wait: real mpv has nothing to report while the first byte is held; the silence is what is asserted
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(timeline.where((e) => e.$2), isEmpty, reason: 'no sound yet');
    server.firstByteGate!.complete();
    server.firstByteGate = null;
    await until(
      () => timeline.any((e) => e.$2),
      timeout: const Duration(seconds: 10),
      what: 'sound after the first byte',
    );
    note('held first byte', timeline);
  }, skip: _enabled ? false : skipMsg);

  test(
    'a stalled body goes silent and sounds again when data is back',
    () async {
      final (engine, port, timeline) = await rig();
      final url = newUrl(port, 'stalled');
      server
        ..stallAfter = 32 * 1024
        ..stallGate = Completer<void>();
      await engine.load(EngineMedia.remote(tok(1), url), play: true);
      await until(
        () => timeline.any((e) => e.$2),
        timeout: const Duration(seconds: 10),
        what: 'first sound',
      );
      await until(
        () => timeline.isNotEmpty && !timeline.last.$2,
        timeout: const Duration(seconds: 30),
        what: 'silence once the buffered data is used up',
      );
      final silentAt = timeline.length;
      server.stallGate!.complete();
      await until(
        () => timeline.length > silentAt && timeline.last.$2,
        timeout: const Duration(seconds: 15),
        what: 'sound when data is back',
      );
      server
        ..stallAfter = null
        ..stallGate = null;
      note('stalled body', timeline);
    },
    skip: _enabled ? false : skipMsg,
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test('a gapless hand-over is silent only briefly', () async {
    final (engine, _, timeline) = await rig();
    final a = EngineMedia(tok(1), '${dir.path}/a.mp3');
    final b = EngineMedia(tok(2), '${dir.path}/a.mp3');
    final rec = EngineRecorder(engine.events);
    await engine.load(a, next: b, play: true);
    await until(
      () => timeline.any((e) => e.$2),
      timeout: const Duration(seconds: 10),
      what: 'sound',
    );
    await rec.waitFor<EngineAdvanced>(
      (e) => e.token.entryId == 2,
      what: 'the hand-over',
    );
    // reuse-ok: test-real-sleep: negative-wait: a short silence at the change would show up in these milliseconds; the absence of a long one is asserted
    await Future<void>.delayed(const Duration(milliseconds: 500));
    note('gapless', timeline);
    for (var i = 1; i < timeline.length; i++) {
      if (!timeline[i - 1].$2 && timeline[i].$2) {
        expect(
          timeline[i].$1 - timeline[i - 1].$1,
          lessThan(150),
          reason: 'a silence at the hand-over must be brief',
        );
      }
    }
    expect(timeline.last.$2, isTrue, reason: 'sounding after the hand-over');
  }, skip: _enabled ? false : skipMsg);
}
