import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import 'support/impl_rig.dart';
import 'support/sniff_bytes.dart';

import '../../support/async_settle.dart';

void main() {
  late ImplRig rig;
  final body = mp3Stream(10000);

  setUp(() async => rig = await ImplRig.start(body: body));
  tearDown(() => rig.close());

  test('urlFor, openOptionsFor and a GET serve the fixture bytes', () async {
    final u = await rig.url();
    final options = await rig.open(u);
    expect(options?.format, 'mp3');
    final (status, bytes) = await rig.get(u);
    expect(status, 200);
    expect(bytes, body);
    final (partial, tail) = await rig.get(u, range: 'bytes=9000-');
    expect(partial, 206);
    expect(tail, body.sublist(9000));
  });

  test('a reinstall refuses the old URL and hands out a new one', () async {
    final old = await rig.url();
    await rig.w.reinstall();
    expect(await rig.open(old), isNull);
    final failure = await rig.port.failureOf(old);
    expect(failure?.kind, RemoteFailureKind.sourceRemoved);
    final fresh = await rig.port.urlFor(rig.ref());
    expect((fresh as RemoteStream).uri, isNot(old));
    expect(await rig.open(fresh.uri), isNotNull);
  });

  group('failureOf', () {
    test('finds a record asked with a differently spelled URI', () async {
      final u = await rig.url(locator: 'a/b');
      rig.lock();
      expect(await rig.open(u), isNull);
      final spelled = Uri(
        scheme: u.scheme,
        host: u.host,
        port: u.port,
        pathSegments: u.pathSegments,
      );
      expect(
        (await rig.port.failureOf(spelled))?.kind,
        RemoteFailureKind.proLocked,
      );
    });

    test('an unknown URL has none', () async {
      final u = await rig.url();
      expect(await rig.port.failureOf(u), isNull);
      expect(
        await rig.port.failureOf(Uri.parse('http://127.0.0.1:1/x')),
        isNull,
      );
    });
  });

  test('prepare runs no script and sends no request', () async {
    final u = await rig.url();
    rig.port.prepare(u);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(rig.w.runner.calls, isEmpty);
    expect(rig.w.fixture.requests, isEmpty);
    expect(rig.w.lockCalls, 0);
  });

  test('a dead server ends its playthroughs busy, then opens again', () async {
    final u = await rig.url();
    expect(await rig.open(u), isNotNull);
    expect(rig.port.playthroughs.lookup(rig.w.key(u)), isNotNull);
    await rig.servers.last.close(force: true);
    await until(() => rig.port.playthroughs.lookup(rig.w.key(u)) == null);
    expect((await rig.port.failureOf(u))?.kind, RemoteFailureKind.busy);
    await until(() => rig.servers.length == 2);
    expect(await rig.open(u), isNotNull);
    expect((await rig.get(u)).$2, body);
  });
}
