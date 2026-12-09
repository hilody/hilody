import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/domain/install/free_rule.dart';

import '../../playback/support/manual_open_clock.dart';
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

  test('the second Free source opens, the third is refused', () async {
    // The gate answers what the Free rule says for the installs, as the
    // app's gate does: the world's install is the second or the third one.
    final u = await rig.url();
    rig.w.locked = lockedStreamingIds(
      unlocked: false,
      liveStreamingIds: ['plugin-first', rig.w.installId],
    );
    expect(rig.w.locked, isEmpty);
    final options = await rig.open(u);
    expect(options?.format, 'mp3');
    final (status, bytes) = await rig.get(u);
    expect(status, 200);
    expect(bytes, body);

    final other = await rig.url(locator: 'song-2');
    rig.w.locked = lockedStreamingIds(
      unlocked: false,
      liveStreamingIds: ['plugin-first', 'plugin-second', rig.w.installId],
    );
    expect(rig.w.locked, {rig.w.installId});
    // The gate keeps an answer for its reuse window.
    (rig.w.clock as ManualOpenClock).advance(
      implLimits.gateReuse + const Duration(seconds: 1),
    );
    expect(await rig.open(other), isNull);
    expect(
      (await rig.port.failureOf(other))?.kind,
      RemoteFailureKind.proLocked,
    );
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

  test('prepare warms one run; the engine open adopts it and serves', () async {
    final u = await rig.url();
    rig.port.prepare(u);
    final key = rig.w.key(u);
    await until(
      () => rig.port.playthroughs.lookup(key)?.opened.isCompleted ?? false,
    );
    expect(rig.w.runner.calls, hasLength(1));
    expect(rig.w.runner.calls.single.urgent, isFalse);
    expect(await rig.port.failureOf(u), isNull);
    expect((await rig.open(u))?.format, 'mp3');
    expect(rig.w.runner.calls, hasLength(1));
    expect((await rig.get(u)).$2, body);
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
