import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../plugins/data/store_test_support.dart' show testInstallId;
import '../../support/async_settle.dart';
import 'support/impl_rig.dart';
import 'support/sniff_bytes.dart';

void main() {
  late ImplRig rig;

  tearDown(() => rig.close());

  group('urlFor answers', () {
    setUp(() async => rig = await ImplRig.start());

    test('a stream: shape, name, install and one URI per track', () async {
      final playable = await rig.port.urlFor(rig.ref());
      final stream = playable as RemoteStream;
      final view = rig.w.watcher.view(rig.w.installId)!;
      expect(stream.installId, rig.w.installId);
      expect(stream.sourceName, 'Audius');
      expect(stream.durationMs, 180000);
      expect(stream.uri.host, '127.0.0.1');
      expect(stream.uri.pathSegments, [
        rig.port.token.value,
        'source-plugin',
        rig.w.installId,
        '${view.installedAt}',
        'song-1',
      ]);
      expect(await rig.url(), stream.uri);
    });

    test('a path-hostile locator is a stream with one spelling', () async {
      final u = await rig.url(locator: 'a b/c');
      expect(u.pathSegments.last, 'a b/c');
      expect(await rig.url(locator: 'a b/c'), u);
    });

    test('an unusable locator is remote', () async {
      for (final locator in ['', '.', '..']) {
        expect(
          await rig.port.urlFor(rig.ref(locator: locator)),
          const Unplayable(UnplayableReason.remote),
          reason: 'locator "$locator"',
        );
      }
    });

    test('an install that is not there or has another account', () async {
      for (final r in [
        rig.ref(installId: testInstallId(9)),
        rig.ref(account: 'install:5'),
      ]) {
        expect(
          await rig.port.urlFor(r),
          const Unplayable(UnplayableReason.sourceRemoved),
        );
      }
      await rig.w.remove();
      expect(
        await rig.port.urlFor(rig.ref()),
        const Unplayable(UnplayableReason.sourceRemoved),
      );
    });

    test('50 calls run nothing, ask no gate and write nothing', () async {
      for (var i = 0; i < 50; i++) {
        await rig.port.urlFor(rig.ref(locator: 'song-$i'));
      }
      expect(rig.w.runner.calls, isEmpty);
      expect(rig.w.lockCalls, 0);
      expect(rig.w.fixture.requests, isEmpty);
      // The database counts are checked when the rig closes.
    });
  });

  group('urlFor and the gate', () {
    setUp(() async => rig = await ImplRig.start());

    test('a locked answer at most one second old is proLocked', () async {
      final u = await rig.url();
      rig.lock();
      expect(await rig.open(u), isNull);
      expect(
        await rig.port.urlFor(rig.ref()),
        const Unplayable(UnplayableReason.proLocked),
      );
      // The answer ages out: unknown gives a stream again.
      rig.w.manual.advance(const Duration(seconds: 2));
      expect(await rig.port.urlFor(rig.ref()), isA<RemoteStream>());
    });

    test('an unknown gate is a stream; the open records the lock', () async {
      rig.lock();
      final u = await rig.url();
      expect(rig.w.lockCalls, 0);
      expect(await rig.open(u), isNull);
      expect((await rig.port.failureOf(u))?.kind, RemoteFailureKind.proLocked);
    });
  });

  group('urlFor and transient states', () {
    test('right after start it waits for the first snapshot', () async {
      rig = await ImplRig.start();
      final playable = await rig.port.urlFor(rig.ref());
      expect(playable, isA<RemoteStream>());
    });

    test('a snapshot that never comes is remote, never removed', () async {
      rig = await ImplRig.start(rows: (w) => SilentRows(w.db));
      final pending = rig.port.urlFor(rig.ref());
      await until(
        () => rig.w.manual.pendingTimers > 0,
        what: 'the ready-wait timer to start',
      );
      rig.w.manual.advance(implLimits.readyWait);
      expect(await pending, const Unplayable(UnplayableReason.remote));
    });

    test('a server that is down keeps its last port', () async {
      rig = await ImplRig.start(body: mp3Stream(10000));
      final before = await rig.url();
      await rig.servers.last.close(force: true);
      final during = await rig.port.urlFor(rig.ref());
      expect((during as RemoteStream).uri, before);
      await until(() => rig.servers.length == 2);
      expect(rig.servers.last.port, before.port);
      expect(await rig.open(before), isNotNull);
      expect((await rig.get(before)).$2, mp3Stream(10000));
    });

    test(
      'a server that cannot bind again: busy at open, then recovers',
      () async {
        rig = await ImplRig.start(body: mp3Stream(10000));
        final u = await rig.url();
        rig.binds.failBind = true;
        await rig.servers.last.close(force: true);
        await until(() => !rig.port.listener.isUp);
        // The last port is still used for URLs.
        expect(await rig.url(), u);
        expect(await rig.open(u), isNull);
        expect((await rig.port.failureOf(u))?.kind, RemoteFailureKind.busy);
        rig.binds.failBind = false;
        expect(await rig.open(u), isNotNull);
        expect(rig.port.listener.isUp, isTrue);
        expect(await rig.port.failureOf(u), isNull);
      },
    );
  });
}
