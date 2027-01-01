import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/failure_log.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../support/async_settle.dart';
import 'support/impl_rig.dart';
import 'support/rig_checks.dart';
import 'support/sniff_bytes.dart';

/// What the plugin run log gets when the proxy meets a failure after
/// `stream.js` succeeded.
void main() {
  late ImplRig rig;
  final logs = RigLogs();

  setUp(() async {
    logs.start();
    rig = await ImplRig.start(body: mp3Stream(10000));
  });
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  List<(String, String, String)> written() => rig.w.runner.proxyFailures;

  void refuseOpen() => rig.w.fixture
    ..status(0, 403)
    ..status(1, 403)
    ..status(2, 403);

  test('a 403 at open after the fresh run writes one server line', () async {
    refuseOpen();
    final u = await rig.url();
    expect(await rig.open(u), isNull);
    expect(written(), [
      (rig.w.installId, 'server', 'proxy http-403 (stream.example.test)'),
    ]);
    final text = written().single.$3;
    for (final bad in ['?', '/', 'sig=', 'a.mp3']) {
      expect(text.contains(bad), isFalse, reason: bad);
    }
  });

  test('the same failure again within the window writes nothing', () async {
    refuseOpen();
    final u = await rig.url();
    expect(await rig.open(u), isNull);
    rig.w.fixture
      ..status(3, 403)
      ..status(4, 403)
      ..status(5, 403);
    expect(await rig.open(u), isNull);
    expect(written(), hasLength(1));
    // After the window the pair is written again.
    rig.w.manual.advance(failureTtl + const Duration(seconds: 1));
    rig.w.fixture
      ..status(6, 403)
      ..status(7, 403)
      ..status(8, 403);
    expect(await rig.open(u), isNull);
    expect(written(), hasLength(2));
  });

  test('a failed stream.js run is not written again', () async {
    rig.w.runner.answer(
      rig.w.installId,
      'music.stream',
      const RunFailed(RunFailReason.internal),
    );
    expect(await rig.open(await rig.url()), isNull);
    expect(written(), isEmpty);
  });

  test('a name that does not resolve writes a network line', () async {
    rig.w.scriptStream(url: 'https://missing.example.test/a.mp3');
    expect(await rig.open(await rig.url()), isNull);
    expect(written().single.$2, 'network');
    expect(written().single.$3, startsWith('proxy unreachable'));
  });

  test('a body cut writes the failure with the upstream host', () async {
    final u = await rig.url();
    expect(await rig.open(u), isNotNull);
    final before = rig.w.fixture.requests.length;
    for (var i = 0; i < 6; i++) {
      rig.w.fixture.status(before + i, 403);
    }
    await rig.get(u).then((_) {}, onError: (_) {});
    await until(() => written().isNotEmpty);
    expect(written().single.$2, 'server');
    expect(written().single.$3, 'proxy http-403 (stream.example.test)');
  });
}
