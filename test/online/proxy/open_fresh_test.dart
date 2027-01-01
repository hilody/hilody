import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import 'support/proxy_world.dart';
import 'support/rig_checks.dart';

/// A cached stream answer the origin refuses at open (a signed URL that went
/// stale) is resolved once more with `fresh`, inside the same open.
void main() {
  late ProxyWorld w;
  final logs = RigLogs();
  setUp(logs.start);
  tearDown(() async {
    await w.close();
    await logs.stopAndCheckToken(w.token.value);
  });

  bool isFresh(Object? input) => input is Map && input['fresh'] == true;

  int freshRuns() => w.runner.calls.where((c) => isFresh(c.input)).length;

  test('a stale cached answer: 403, one fresh run, it plays', () async {
    w = await ProxyWorld.start();
    w.fixture.status(0, 403);
    final u = w.url();
    expect((await w.open(u))?.format, 'mp3');
    expect(w.runner.callsOf(w.installId, 'music.stream'), 2);
    expect(freshRuns(), 1);
    // The fresh run is the second one: the first used the plugin's cache.
    expect(isFresh(w.runner.calls.last.input), isTrue);
    expect(isFresh(w.runner.calls.first.input), isFalse);
    expect(w.failureOf(u), isNull);
  });

  test('410 at open is retried fresh too', () async {
    w = await ProxyWorld.start();
    w.fixture.status(0, 410);
    expect((await w.open(w.url()))?.format, 'mp3');
    expect(freshRuns(), 1);
  });

  test('the fresh answer refused as well: failure, no third run', () async {
    w = await ProxyWorld.start();
    w.fixture
      ..status(0, 403)
      ..status(1, 403)
      ..status(2, 403);
    final u = w.url();
    expect(await w.open(u), isNull);
    expect(w.runner.callsOf(w.installId, 'music.stream'), 2);
    expect(freshRuns(), 1);
    final f = w.failureOf(u)!;
    expect(f.kind, RemoteFailureKind.track);
    expect(f.code, 'http-403');
  });

  test('a good answer never runs fresh', () async {
    w = await ProxyWorld.start();
    expect((await w.open(w.url()))?.format, 'mp3');
    expect(w.runner.callsOf(w.installId, 'music.stream'), 1);
    expect(freshRuns(), 0);
  });

  test('other failures are not retried', () async {
    w = await ProxyWorld.start();
    w.fixture.status(0, 404);
    final u = w.url();
    expect(await w.open(u), isNull);
    expect(w.runner.callsOf(w.installId, 'music.stream'), 1);
    expect(w.failureOf(u)?.code, 'http-404');
  });

  test('a failed stream run is not retried fresh', () async {
    w = await ProxyWorld.start();
    w.runner.answer(
      w.installId,
      'music.stream',
      RunOk(jsonEncode({'nope': true})),
    );
    expect(await w.open(w.url()), isNull);
    expect(w.runner.callsOf(w.installId, 'music.stream'), 1);
  });
}
